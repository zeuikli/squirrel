//
//  ChatGPTBridge.swift
//  Squirrel
//
//  Ported from LizardType (Sources/Bridge/ChatGPTBridge.swift), extended with
//  a persistent WKWebsiteDataStore so a login performed in the Settings UI
//  survives restarts without re-exporting cookies.json (SPEC §14.5).
//
//  Drives ChatGPT's web endpoints from inside a warmed, logged-in WKWebView so
//  requests inherit the real browser context (cleared Cloudflare + cookies).
//
//  Flow: persistent session (UI login) or cookies.json → load chatgpt.com
//    → /api/auth/session (bearer) → /backend-api/transcribe
//    → /backend-api/conversation (cleanup)
//

import Foundation
import WebKit

@MainActor
final class ChatGPTBridge: NSObject, WKNavigationDelegate, SpeechProvider {

  enum BridgeError: LocalizedError {
    case notReady
    case noAccount                 // session expired / cookies invalid
    case http(Int, String)
    case badResponse(String)
    var errorDescription: String? {
      switch self {
      case .notReady:           return "Bridge not ready (page still loading)"
      case .noAccount:          return "Not logged in — sign in from Voice Settings"
      case .http(let c, let b): return "HTTP \(c): \(b)"
      case .badResponse(let s): return "Unexpected response: \(s)"
      }
    }
  }

  static let domainSuffix = "chatgpt.com"
  private static let sessionFile = "chatgpt-session.json"

  /// One in-memory data store shared by the bridge and the Settings login
  /// WebView, so a UI login is immediately visible to the bridge within the
  /// process. Persistence across restarts is handled by `SessionStore` (a
  /// self-managed cookie file), NOT WebKit's Keychain-backed identifier store —
  /// see SPEC §4.8 for why the latter caused Keychain prompts on every launch.
  private static let sharedStore = WKWebsiteDataStore.nonPersistent()
  static func sessionDataStore() -> WKWebsiteDataStore { sharedStore }

  /// Snapshot the logged-in cookies from the shared store to disk. Callable
  /// without a warmed WebView (e.g. right after the Settings login window closes).
  static func persistSharedSession() async {
    let cookies = await sharedStore.httpCookieStore.cookiesSnapshot()
    SessionStore.saveCookies(cookies, domainSuffix: domainSuffix, file: sessionFile)
  }

  let webView: WKWebView
  private(set) var isReady = false
  private var readyWaiters: [CheckedContinuation<Void, Never>] = []
  private var navigationGeneration: UInt64 = 0
  private var lastActivity = Date()
  private var lastReload = Date()

  private var cachedToken: String?
  private var tokenFetchedAt: Date = .distantPast
  private let tokenTTL: TimeInterval = 240
  private let defaultTimeoutMs = 25_000

  override init() {
    let cfg = WKWebViewConfiguration()
    cfg.websiteDataStore = ChatGPTBridge.sessionDataStore()
    webView = WKWebView(frame: .init(x: 0, y: 0, width: 1024, height: 768), configuration: cfg)
    super.init()
    webView.navigationDelegate = self
  }

  // MARK: - Lifecycle

  /// Warm the bridge. If `cookiesPath` is non-empty, inject the exported
  /// cookies first (legacy path); otherwise rely on the persistent session
  /// established via the Settings UI login. Safe to call again to re-warm.
  func start(cookiesPath: String) async throws {
    navigationGeneration &+= 1
    isReady = false
    cachedToken = nil
    tokenFetchedAt = .distantPast
    let store = webView.configuration.websiteDataStore.httpCookieStore
    if !cookiesPath.isEmpty {
      let cookies = try CookieLoader.load(from: cookiesPath)
      for c in cookies { await store.setCookie(c) }
    } else {
      await restoreSessionIfNeeded(into: store)
    }
    webView.load(URLRequest(url: URL(string: "https://chatgpt.com/")!))
  }

  /// Reload after a long idle stretch to bound WebContent memory growth.
  func recycleIfIdle(idleThreshold: TimeInterval = 600) {
    guard isReady else { return }
    let now = Date()
    guard now.timeIntervalSince(lastActivity) > idleThreshold,
          now.timeIntervalSince(lastReload) > idleThreshold else { return }
    navigationGeneration &+= 1
    lastReload = now
    isReady = false
    cachedToken = nil
    tokenFetchedAt = .distantPast
    webView.reload()
  }

  /// Seed the shared store from the self-managed session file on a cold process
  /// (the store starts empty each launch). No-op once a session is present —
  /// e.g. after a UI login — so we never clobber fresher cookies with file ones.
  private func restoreSessionIfNeeded(into store: WKHTTPCookieStore) async {
    let existing = await store.cookiesSnapshot()
    if existing.contains(where: { $0.domain.hasSuffix(Self.domainSuffix) }) { return }
    guard let cookies = SessionStore.loadCookies(file: Self.sessionFile, domainSuffix: Self.domainSuffix) else { return }
    for c in cookies { await store.setCookie(c) }
  }

  func waitUntilReady(timeout: TimeInterval = 15) async {
    if isReady { return }
    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
      readyWaiters.append(cont)
      Task { @MainActor [weak self] in
        try? await Task.sleep(nanoseconds: UInt64(max(1.0, timeout) * 1_000_000_000))
        guard let self, !self.isReady, !self.readyWaiters.isEmpty else { return }
        self.resumeWaiters()
      }
    }
  }

  nonisolated func webView(_ wv: WKWebView, didFinish nav: WKNavigation!) {
    Task { @MainActor in
      let gen = self.navigationGeneration
      // small settle for any CF/app bootstrapping
      try? await Task.sleep(nanoseconds: 1_500_000_000)
      guard self.navigationGeneration == gen else { return }
      self.isReady = true
      self.resumeWaiters()
    }
  }

  nonisolated func webView(_ wv: WKWebView, didFail nav: WKNavigation!, withError error: Error) {
    Task { @MainActor in self.resumeWaiters() }
  }

  nonisolated func webView(_ wv: WKWebView, didFailProvisionalNavigation nav: WKNavigation!, withError error: Error) {
    Task { @MainActor in self.resumeWaiters() }
  }

  private func resumeWaiters() {
    let waiters = readyWaiters
    readyWaiters.removeAll()
    for w in waiters { w.resume() }
  }

  // MARK: - Auth

  @discardableResult
  func accessToken(forceRefresh: Bool = false) async throws -> String {
    if !forceRefresh, let t = cachedToken, Date().timeIntervalSince(tokenFetchedAt) < tokenTTL {
      return t
    }
    let js = """
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), timeoutMs);
    try {
      const r = await fetch('/api/auth/session', { credentials: 'include', signal: ctrl.signal });
      const s = await r.json().catch(() => ({}));
      return JSON.stringify({
        status: r.status,
        token: (s && s.accessToken) || null,
        user: (s && s.user && (s.user.email || s.user.id)) || null
      });
    } catch (e) {
      return JSON.stringify({ status: 0, error: String(e) });
    } finally { clearTimeout(timer); }
    """
    let json = try await runJSON(js, args: ["timeoutMs": defaultTimeoutMs])
    guard let token = json["token"] as? String, !token.isEmpty else {
      throw BridgeError.noAccount
    }
    cachedToken = token
    tokenFetchedAt = Date()
    await Self.persistSharedSession()   // snapshot the verified session to disk
    return token
  }

  // MARK: - Transcribe

  /// POST audio to /backend-api/transcribe. Returns the raw transcript text.
  /// `model` is unused — ChatGPT picks its own transcription model. `prompt`
  /// is unsupported by this endpoint; Traditional Chinese is enforced by the
  /// cleanup pass instead (SPEC §4.5b).
  func transcribe(audioURL: URL, language: String, model: String, prompt: String, durationMs: Double) async throws -> String {
    guard isReady else { throw BridgeError.notReady }
    lastActivity = Date()
    let data = try Data(contentsOf: audioURL)
    let b64 = data.base64EncodedString()
    let name = audioURL.lastPathComponent
    let mime = audioURL.pathExtension == "wav" ? "audio/wav" : "audio/mp4"

    func attempt(_ token: String) async throws -> [String: Any] {
      let js = """
      const bin = atob(audioB64);
      const bytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      const blob = new Blob([bytes], { type: mime });
      const fd = new FormData();
      fd.append('file', blob, filename);
      fd.append('language', language);
      fd.append('duration_ms', String(durationMs));
      const ctrl = new AbortController();
      const timer = setTimeout(() => ctrl.abort(), timeoutMs);
      try {
        const res = await fetch('/backend-api/transcribe', {
          method: 'POST', body: fd, credentials: 'include', signal: ctrl.signal,
          headers: { 'Authorization': 'Bearer ' + token, 'oai-language': language }
        });
        return JSON.stringify({ status: res.status, body: (await res.text()).slice(0, 4000) });
      } catch (e) {
        return JSON.stringify({ status: 0, body: String(e) });
      } finally { clearTimeout(timer); }
      """
      return try await runJSON(js, args: [
        "audioB64": b64, "filename": name, "mime": mime,
        "language": language, "durationMs": Int(durationMs.rounded()),
        "token": token, "timeoutMs": defaultTimeoutMs
      ])
    }

    var token = try await accessToken()
    var res = try await attempt(token)
    var status = (res["status"] as? Int) ?? 0
    // 401/429-no-account → token stale; refresh once and retry.
    if status == 401 || status == 429 {
      token = try await accessToken(forceRefresh: true)
      res = try await attempt(token)
      status = (res["status"] as? Int) ?? 0
    }
    guard status == 200, let body = res["body"] as? String else {
      throw BridgeError.http(status, (res["body"] as? String) ?? "")
    }
    guard let bdata = body.data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: bdata) as? [String: Any],
          let text = obj["text"] as? String else {
      throw BridgeError.badResponse(body)
    }
    return text.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  // MARK: - Cleanup (LLM pass)

  /// Send `prompt + raw` to /backend-api/conversation; return the cleaned text.
  func cleanup(raw: String, prompt: String, model: String, language: String) async throws -> String {
    guard isReady else { throw BridgeError.notReady }
    lastActivity = Date()
    let message = VoicePrompts.cleanupMessage(prompt: prompt, raw: raw)

    func attempt(_ token: String) async throws -> [String: Any] {
      let js = """
      const uuid = () => (crypto.randomUUID ? crypto.randomUUID()
        : 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, c => {
            const r = Math.random()*16|0; return (c==='x'?r:(r&3|8)).toString(16); }));
      const body = {
        action: 'next',
        messages: [{ id: uuid(), author: { role: 'user' },
          content: { content_type: 'text', parts: [message] } }],
        parent_message_id: 'client-created-root',
        model: model,
        timezone_offset_min: new Date().getTimezoneOffset(),
        history_and_training_disabled: true,
        conversation_mode: { kind: 'primary_assistant' }
      };
      const ctrl = new AbortController();
      const timer = setTimeout(() => ctrl.abort(), timeoutMs);
      try {
        const res = await fetch('/backend-api/conversation', {
          method: 'POST', credentials: 'include', signal: ctrl.signal,
          headers: { 'Content-Type': 'application/json', 'Authorization': 'Bearer ' + token,
                     'accept': 'text/event-stream', 'oai-language': language },
          body: JSON.stringify(body)
        });
        if (!res.ok) return JSON.stringify({ status: res.status, error: (await res.text()).slice(0, 400) });
        const ctext = await res.text();
        let answer = '';
        for (const rawLine of ctext.split('\\n')) {
          const line = rawLine.trimEnd();
          if (!line.startsWith('data: ')) continue;
          const p = line.slice(6).trim();
          if (p === '[DONE]') break;
          try {
            const o = JSON.parse(p);
            const m = o.message || (o.v && o.v.message);
            if (m && m.author && m.author.role === 'assistant'
                && m.content && Array.isArray(m.content.parts)) {
              const s = m.content.parts.join('');
              if (s && s.length >= answer.length) answer = s;
            }
          } catch (e) {}
        }
        return JSON.stringify({ status: res.status, text: answer });
      } catch (e) {
        return JSON.stringify({ status: 0, error: String(e) });
      } finally { clearTimeout(timer); }
      """
      return try await runJSON(js, args: [
        "message": message, "model": model, "token": token,
        "language": language, "timeoutMs": defaultTimeoutMs
      ])
    }

    var token = try await accessToken()
    var json = try await attempt(token)
    var status = (json["status"] as? Int) ?? 0
    if status == 401 || status == 429 {
      token = try await accessToken(forceRefresh: true)
      json = try await attempt(token)
      status = (json["status"] as? Int) ?? 0
    }
    guard status == 200 else {
      throw BridgeError.http(status, (json["error"] as? String) ?? "")
    }
    let text = (json["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { throw BridgeError.badResponse("empty cleanup result") }
    return text
  }

  // MARK: - JS helper

  /// Run a JS function body that returns a JSON string; decode to a dictionary.
  private func runJSON(_ body: String, args: [String: Any]) async throws -> [String: Any] {
    let result = try await webView.callAsyncJavaScript(body, arguments: args, in: nil, contentWorld: .page)
    guard let s = result as? String, let d = s.data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
      throw BridgeError.badResponse(String(describing: result))
    }
    return obj
  }
}
