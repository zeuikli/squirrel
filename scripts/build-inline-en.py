#!/usr/bin/env python3
"""Build a clean, collision-free inline English dictionary for Rime bopomo_onion.

Features:
  1. Drops 2-3 letter garbage abbreviations that collide with Zhuyin (e.g. bj, xu).
  2. Automatically excludes ALL valid 1-syllable toneless Daqian Bopomofo key sequences.
  3. Includes curated modern tech words with canonical casing (GitHub, macOS, TypeScript, ...).
  4. Includes common English typo auto-corrections (lowercase & capitalized, e.g. buikd->build,
     gihub->GitHub, recieve->receive, comit->commit, reivew->review).
"""
from __future__ import annotations

import argparse
from pathlib import Path

# Canonical casing for common tech / brand / platform / language proper nouns (code -> display text)
TECH_CANONICAL: dict[str, str] = {
    # AI & Developer Platforms
    "github": "GitHub", "gitlab": "GitLab", "bitbucket": "Bitbucket",
    "chatgpt": "ChatGPT", "openai": "OpenAI", "anthropic": "Anthropic",
    "deepmind": "DeepMind", "claude": "Claude", "gemini": "Gemini",
    "deepseek": "DeepSeek", "llama": "Llama", "mistral": "Mistral",
    "whisper": "Whisper", "midjourney": "Midjourney", "copilot": "Copilot",
    "huggingface": "HuggingFace", "arxiv": "arXiv",
    "antigravity": "Antigravity", "cursor": "Cursor", "vscode": "VSCode",
    "xcode": "Xcode", "pycharm": "PyCharm", "intellij": "IntelliJ",
    "webstorm": "WebStorm", "stackoverflow": "StackOverflow",
    "homebrew": "Homebrew", "cocoapods": "CocoaPods", "testflight": "TestFlight",
    "appstore": "AppStore", "dockerfile": "Dockerfile", "makefile": "Makefile",
    # Major Tech Companies & Apps
    "google": "Google", "apple": "Apple", "microsoft": "Microsoft",
    "amazon": "Amazon", "meta": "Meta", "nvidia": "NVIDIA",
    "tesla": "Tesla", "intel": "Intel", "qualcomm": "Qualcomm",
    "tsmc": "TSMC", "youtube": "YouTube", "facebook": "Facebook",
    "instagram": "Instagram", "threads": "Threads", "linkedin": "LinkedIn",
    "tiktok": "TikTok", "twitter": "Twitter", "reddit": "Reddit",
    "discord": "Discord", "slack": "Slack", "telegram": "Telegram",
    "whatsapp": "WhatsApp", "wechat": "WeChat", "notion": "Notion",
    "linear": "Linear", "figma": "Figma", "canva": "Canva",
    "adobe": "Adobe", "photoshop": "Photoshop", "wordpress": "WordPress",
    "shopify": "Shopify", "stripe": "Stripe", "paypal": "PayPal",
    "wikipedia": "Wikipedia", "cloudflare": "Cloudflare", "vercel": "Vercel",
    "netlify": "Netlify", "supabase": "Supabase", "firebase": "Firebase",
    # OS, Devices & Ecosystem
    "macos": "macOS", "ios": "iOS", "ipados": "iPadOS",
    "watchos": "watchOS", "visionos": "visionOS", "android": "Android",
    "windows": "Windows", "linux": "Linux", "ubuntu": "Ubuntu",
    "iphone": "iPhone", "ipad": "iPad", "macbook": "MacBook",
    "airpods": "AirPods", "applewatch": "AppleWatch",
    "wifi": "WiFi", "bluetooth": "Bluetooth",
    # Languages, Frameworks & Infra
    "python": "Python", "javascript": "JavaScript", "typescript": "TypeScript",
    "swift": "Swift", "swiftui": "SwiftUI", "kotlin": "Kotlin",
    "golang": "Golang", "java": "Java", "rust": "Rust",
    "react": "React", "nextjs": "NextJS", "vuejs": "VueJS",
    "nuxtjs": "NuxtJS", "angular": "Angular", "svelte": "Svelte",
    "tailwind": "Tailwind", "nodejs": "NodeJS", "fastapi": "FastAPI",
    "django": "Django", "flask": "Flask", "flutter": "Flutter",
    "pytorch": "PyTorch", "tensorflow": "TensorFlow",
    "mongodb": "MongoDB", "postgresql": "PostgreSQL", "mysql": "MySQL",
    "redis": "Redis", "sqlite": "SQLite", "graphql": "GraphQL",
    "docker": "Docker", "kubernetes": "Kubernetes", "nginx": "Nginx",
    "apache": "Apache", "kafka": "Kafka", "elasticsearch": "Elasticsearch",
    "terraform": "Terraform", "ansible": "Ansible",
    "cuda": "CUDA", "llvm": "LLVM", "cmake": "CMake",
    # Docs & Protocols
    "readme": "README", "changelog": "CHANGELOG",
    "oauth": "OAuth", "grpc": "gRPC", "https": "HTTPS", "http": "HTTP",
    "html": "HTML", "scss": "SCSS", "toml": "TOML", "json": "JSON",
    "yaml": "YAML", "jpeg": "JPEG", "webp": "WebP", "hdmi": "HDMI",
    # IME Projects
    "squirrel": "Squirrel", "stoat": "Stoat", "rime": "Rime",
    "opencc": "OpenCC", "projectkey": "ProjectKey", "chiakey": "ChiaKey",
    "bopomola": "BopoMola", "mcbopomofo": "McBopomofo",
    # Safe 3-letter tech acronyms (filtered against valid Bopomofo syllables below)
    "api": "API", "app": "app", "bug": "bug", "cli": "CLI",
    "cpu": "CPU", "css": "CSS", "csv": "CSV", "dmg": "DMG",
    "dns": "DNS", "git": "Git", "gpu": "GPU", "gui": "GUI",
    "jpg": "JPG", "llm": "LLM", "mac": "Mac", "pdf": "PDF",
    "png": "PNG", "ram": "RAM", "sdk": "SDK", "sql": "SQL",
    "ssh": "SSH", "svg": "SVG", "tsv": "TSV", "url": "URL",
    "usb": "USB", "vim": "Vim", "vue": "Vue", "xml": "XML",
    "zip": "ZIP", "cdn": "CDN", "vpn": "VPN", "ssl": "SSL",
    "tls": "TLS", "tcp": "TCP", "udp": "UDP", "tpu": "TPU",
    "npu": "NPU", "ssd": "SSD", "jwt": "JWT", "uri": "URI",
    "ipa": "IPA", "apk": "APK",
}

# Common English typo auto-corrections (typo_lower -> corrected_text)
# Both lowercase and first-letter-capitalized codes are registered.
TYPO_FIXES: dict[str, str] = {
    # Dev / everyday workflow typos
    "buikd": "build", "biuld": "build", "bulid": "build", "builk": "build",
    "gihub": "GitHub", "gtihub": "GitHub", "githb": "GitHub", "githbu": "GitHub", "gituhb": "GitHub",
    "githun": "GitHub", "githuv": "GitHub",
    "reivew": "review", "reveiw": "review", "revire": "review",
    "comit": "commit", "commmit": "commit", "commti": "commit",
    "brnach": "branch", "barcnh": "branch", "brach": "branch",
    "merg": "merge", "megre": "merge",
    "puhs": "push", "puah": "push", "psuh": "push",
    "pytohn": "python", "pyhton": "python",
    "swfit": "swift", "siwft": "swift",
    "doker": "docker", "dcoker": "docker",
    "claud": "Claude", "calude": "Claude",
    "gmini": "Gemini", "gemni": "Gemini",
    "squrrel": "Squirrel", "squirel": "Squirrel", "squirrell": "Squirrel",
    "excode": "Xcode", "xcdoe": "Xcode",
    "gihlab": "GitLab", "gtilab": "GitLab",
    "chagpt": "ChatGPT", "chatgtp": "ChatGPT",
    "macso": "macOS", "maocs": "macOS",
    "iphoen": "iPhone", "ihpone": "iPhone",
    # General high-frequency English spelling typos
    "teh": "the", "adn": "and", "wiht": "with", "taht": "that", "htis": "this",
    "waht": "what", "wich": "which", "thier": "their", "abotu": "about", "jsut": "just",
    "recieve": "receive", "seperate": "separate", "occured": "occurred",
    "untill": "until", "becuase": "because", "definately": "definitely",
    "accomodate": "accommodate", "enviroment": "environment", "occurence": "occurrence",
    "sucess": "success", "tpye": "type", "fomr": "form",
    "dont": "don't", "cant": "can't", "wont": "won't", "didnt": "didn't",
    "doesnt": "doesn't", "isnt": "isn't", "wasnt": "wasn't", "arent": "aren't",
    "couldnt": "couldn't", "shouldnt": "shouldn't", "wouldnt": "wouldn't",
    "gogle": "google", "yotuube": "YouTube", "youtuve": "YouTube",
    "javascrpt": "JavaScript", "typescrpt": "TypeScript",
    # Expanded high-frequency Wikipedia / everyday English misspellings
    "abscence": "absence", "accross": "across", "acheive": "achieve", "acknowlege": "acknowledge",
    "adress": "address", "agressive": "aggressive", "allready": "already", "amature": "amateur",
    "anywayz": "anyway", "apparantly": "apparently", "arguement": "argument", "assistence": "assistance",
    "availabe": "available", "avalable": "available", "awfull": "awful",
    "beggining": "beginning", "beleive": "believe", "belive": "believe", "benifit": "benefit",
    "buisness": "business", "bussiness": "business", "calender": "calendar", "catagory": "category",
    "changable": "changeable", "cheif": "chief", "chosing": "choosing", "collegue": "colleague",
    "commited": "committed", "commitee": "committee", "comparision": "comparison",
    "compatability": "compatibility", "compatiblity": "compatibility", "completly": "completely",
    "concious": "conscious", "configration": "configuration", "confim": "confirm",
    "congradulations": "congratulations", "consistant": "consistent", "continous": "continuous",
    "controler": "controller", "conveniance": "convenience", "convient": "convenient",
    "correspondance": "correspondence", "curent": "current", "currenly": "currently",
    "decesion": "decision", "decison": "decision", "definate": "definite", "definitly": "definitely",
    "dependance": "dependence", "dependancy": "dependency", "deprecate": "deprecated",
    "desciption": "description", "descripton": "description", "develope": "develop",
    "developement": "development", "developr": "developer", "dicision": "decision",
    "diferent": "different", "diffrent": "different", "dificult": "difficult",
    "disapear": "disappear", "disapoint": "disappoint", "documention": "documentation",
    "dowload": "download", "downlaod": "download", "efficent": "efficient",
    "embarass": "embarrass", "envoirment": "environment", "enviornment": "environment",
    "equipement": "equipment", "equivelant": "equivalent", "eror": "error", "errro": "error",
    "esential": "essential", "excelent": "excellent", "existance": "existence",
    "experiance": "experience", "explane": "explain", "explaination": "explanation",
    "extention": "extension", "faciliate": "facilitate", "familar": "familiar",
    "febuary": "February", "firend": "friend", "foriegn": "foreign", "forword": "forward",
    "freind": "friend", "fuction": "function", "funtion": "function", "garantee": "guarantee",
    "generaly": "generally", "goverment": "government", "grammer": "grammar",
    "greatful": "grateful", "guarentee": "guarantee", "happpend": "happened",
    "happend": "happened", "harrass": "harass", "heighth": "height", "helo": "hello",
    "hlep": "help", "humourous": "humorous", "ignorence": "ignorance", "imediately": "immediately",
    "immediatly": "immediately", "impliment": "implement", "importent": "important",
    "improvment": "improvement", "incase": "in case", "independant": "independent",
    "indespensible": "indispensable", "informtion": "information", "infomation": "information",
    "initail": "initial", "inital": "initial", "instal": "install", "instll": "install",
    "intall": "install", "intergrate": "integrate", "intersted": "interested",
    "interuption": "interruption", "knowlege": "knowledge", "langauge": "language",
    "languge": "language", "liason": "liaison", "libary": "library", "librray": "library",
    "licese": "license", "lisence": "license", "maintanance": "maintenance",
    "maintainance": "maintenance", "managment": "management", "mangment": "management",
    "manger": "manager", "measurment": "measurement", "memroy": "memory", "mesage": "message",
    "messge": "message", "millenium": "millennium", "mispell": "misspell", "moduel": "module",
    "neccessary": "necessary", "necesary": "necessary", "nessasary": "necessary",
    "noticable": "noticeable", "notifcation": "notification", "numebr": "number",
    "ocassion": "occasion", "occurance": "occurrence", "ofcourse": "of course",
    "oficial": "official", "ommit": "omit", "opertunity": "opportunity", "optmize": "optimize",
    "optimze": "optimize", "orignal": "original", "outpt": "output", "overide": "override",
    "packge": "package", "pakage": "package", "parrallel": "parallel", "particluar": "particular",
    "pasword": "password", "passwrd": "password", "peform": "perform", "performace": "performance",
    "perfomance": "performance", "permision": "permission", "persistant": "persistent",
    "peice": "piece", "pleas": "please", "plese": "please", "plase": "please",
    "posible": "possible", "possable": "possible", "preffer": "prefer", "prefered": "preferred",
    "premission": "permission", "preformance": "performance", "privelege": "privilege",
    "priviledge": "privilege", "probaly": "probably", "probaby": "probably",
    "proccess": "process", "progam": "program", "programe": "program", "projct": "project",
    "promt": "prompt", "protocal": "protocol", "publsh": "publish", "pubish": "publish",
    "qeury": "query", "querey": "query", "questionaire": "questionnaire", "realy": "really",
    "reccomend": "recommend", "recomend": "recommend", "reconize": "recognize",
    "refered": "referred", "refernce": "reference", "refrence": "reference",
    "relese": "release", "releas": "release", "relase": "release", "relevnt": "relevant",
    "rember": "remember", "remeber": "remember", "repositary": "repository", "repositry": "repository",
    "requst": "request", "reqeust": "request", "requirment": "requirement",
    "resourse": "resource", "responce": "response", "resposne": "response",
    "resut": "result", "retreive": "retrieve", "returm": "return", "reutrn": "return",
    "runing": "running", "sate": "state", "scedule": "schedule", "schedual": "schedule",
    "scipt": "script", "scritp": "script", "serach": "search", "seach": "search",
    "secuirty": "security", "securty": "security", "serevr": "server", "sever": "server",
    "servie": "service", "servce": "service", "seting": "setting", "settng": "setting",
    "shoud": "should", "similiar": "similar", "sincerly": "sincerely", "sofware": "software",
    "softwre": "software", "somthing": "something", "soucre": "source", "soruce": "source",
    "speical": "special", "speach": "speech", "startd": "started", "statment": "statement",
    "statuss": "status", "strcuture": "structure", "structre": "structure",
    "succesful": "successful", "successfull": "successful", "suprise": "surprise",
    "supress": "suppress", "swich": "switch", "sytstem": "system", "systm": "system",
    "tabe": "table", "targte": "target", "templat": "template", "templete": "template",
    "thansk": "thanks", "thanx": "thanks", "themself": "themselves", "threds": "threads",
    "tiem": "time", "togather": "together", "togehter": "together", "tommorow": "tomorrow",
    "tomorow": "tomorrow", "toolong": "too long", "transacion": "transaction",
    "triger": "trigger", "truely": "truly", "unbeleivable": "unbelievable",
    "undersand": "understand", "unfortunatly": "unfortunately", "upadte": "update",
    "updte": "update", "upoload": "upload", "uplod": "upload", "uplaod": "upload",
    "usally": "usually", "usefull": "useful", "valdiate": "validate", "valide": "valid",
    "verion": "version", "versoin": "version", "verson": "version", "verfy": "verify",
    "wether": "whether", "whith": "with", "widnow": "window", "windwo": "window",
    "worklow": "workflow", "workflwo": "workflow", "writting": "writing", "writen": "written",
    "yestarday": "yesterday", "yestrday": "yesterday",
    # Extra dev/AI/Apple brand typo fixes
    "antigravty": "Antigravity", "antigavity": "Antigravity", "antigrvity": "Antigravity",
    "gihubactions": "GitHub", "kuberenetes": "Kubernetes", "kubernets": "Kubernetes",
    "postgress": "PostgreSQL", "postgre": "PostgreSQL", "mongdb": "MongoDB",
    "typecript": "TypeScript", "javascirpt": "JavaScript", "pytoch": "PyTorch",
    "tensorflw": "TensorFlow", "cloudflre": "Cloudflare", "supabse": "Supabase",
    "vercle": "Vercel", "figam": "Figma", "notoin": "Notion", "disord": "Discord",
    "telegrame": "Telegram", "whatapp": "WhatsApp", "instgram": "Instagram",
    "facebok": "Facebook", "twiter": "Twitter", "linkedn": "LinkedIn",
    "wikipeda": "Wikipedia", "hombrew": "Homebrew", "testfligt": "TestFlight",
    "appstor": "AppStore", "macbok": "MacBook", "airpod": "AirPods",
    "ipda": "iPad", "ipados": "iPadOS", "watchs": "watchOS", "andriod": "Android",
    "windwos": "Windows", "linxu": "Linux", "ubntu": "Ubuntu", "nvidai": "NVIDIA",
    "microsfot": "Microsoft", "amazn": "Amazon", "anthopic": "Anthropic",
    "deepmnd": "DeepMind", "deepsek": "DeepSeek", "copilt": "Copilot",
    "huggingfce": "HuggingFace", "stoatkb": "Stoat", "chiaky": "ChiaKey",
    "bopomla": "BopoMola", "mcbopomfo": "McBopomofo", "proejctkey": "ProjectKey",
    # Dev-workflow / AI-agent vocabulary typos
    "harnes": "harness",
    "hanress": "harness",
    "harnass": "harness",
    "harnness": "harness",
    "hraness": "harness",
    "envirnoment": "environment",
    "depedency": "dependency",
    "refator": "refactor",
    "refactr": "refactor",
    "reposatory": "repository",
    "repositroy": "repository",
    "authenication": "authentication",
    "authetication": "authentication",
    "configuraton": "configuration",
    "confguration": "configuration",
    "documentaion": "documentation",
    "implmentation": "implementation",
    "implementaion": "implementation",
    "infrastucture": "infrastructure",
    "archtecture": "architecture",
    "architecure": "architecture",
    "deploymnet": "deployment",
    "optmization": "optimization",
    "specifcation": "specification",
    "framwork": "framework",
    "endpiont": "endpoint",
    "paylaod": "payload",
    "wrokflow": "workflow",
    "pipline": "pipeline",
    "pipleine": "pipeline",
    "benchmrak": "benchmark",
    "regresion": "regression",
    "determinstic": "deterministic",
    "asyncronous": "asynchronous",
    "syncronous": "synchronous",
    "concurency": "concurrency",
    "lateny": "latency",
    "throughtput": "throughput",
    "sandbx": "sandbox",
    "rollbak": "rollback",
    "subagnet": "subagent",
    "promtp": "prompt",
    "contxt": "context",
    "embeding": "embedding",
    "inferance": "inference",
    "midleware": "middleware",
    "scafold": "scaffold",
    "deprecatd": "deprecated",
    "namepsace": "namespace",
    "validaton": "validation",
    "encrption": "encryption",
    "orchestraton": "orchestration",
    "obeservability": "observability",
    "serialzation": "serialization",
    "guardrial": "guardrail",
    "hallucniation": "hallucination",
    "tokenzier": "tokenizer",
    "chekpoint": "checkpoint",
    "debuger": "debugger",
    "complier": "compiler",
    "migraton": "migration",
    "transacton": "transaction",
    "scheduelr": "scheduler",
}


def valid_bopomofo_syllables() -> set[str]:
    inits = set("1qaz2wsxedcrfv5tgbyhn") | {""}
    meds = set("ujm") | {""}
    fins = set("8ik,9ol.0p;/-") | {""}
    out = set()
    for a in inits:
        for b in meds:
            for c in fins:
                s = a + b + c
                if s:
                    out.add(s)
    return out


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default=str(Path.home() / "Library/Rime/inline_en.dict.yaml"))
    parser.add_argument("--onion-dir", default="/Users/zeuik/squirrel/data/onion")
    parser.add_argument("--max-words", type=int, default=60000, help="Cap extra ECDICT words (0=unlimited); keeps all tech/typos")
    args = parser.parse_args()

    zh_syllables = valid_bopomofo_syllables()
    seen: set[tuple[str, str]] = set()
    rows: list[tuple[str, str]] = []

    def add(text: str, code: str) -> None:
        if code.lower() in zh_syllables:
            return
        key = (text, code)
        if key in seen:
            return
        seen.add(key)
        rows.append(key)

    # 1. Canonical tech words (lowercase + canonical + capitalized code)
    for code, display in TECH_CANONICAL.items():
        add(display, code)
        if display != code:
            add(display, display)
            cap = code[:1].upper() + code[1:]
            add(display, cap)

    # 2. English typo auto-corrections (lowercase + capitalized code)
    for typo, fix in TYPO_FIXES.items():
        add(fix, typo)
        cap = typo[:1].upper() + typo[1:]
        add(fix, cap)

    # 2b. Every exact (text == code) word of the hot hint list must also be typeable in full:
    # the Lua hint translator never offers a word once it has been typed completely, so a word
    # missing from this dictionary (workflow, endpoint, debug ...) would show nothing at all.
    hot = Path(__file__).resolve().parent.parent / "config" / "inline_en_hot.txt"
    if hot.exists():
        for raw in hot.read_text(encoding="utf-8").splitlines():
            text, _, code = raw.partition("\t")
            if text and text == code and text.isalpha() and text.isascii() and len(text) >= 4:
                add(text, code)

    # 3. Clean ECDICT words (len >= 4) across ALL letters a-z.
    # When --max-words > 0, DO NOT truncate alphabetically (easy_en_lower.dict.yaml is
    # sorted A->Z with no weights!). Instead, intersect with /usr/share/dict/words (when
    # available) and prioritize shorter everyday words (4..12 chars) across all 26 letters.
    cap = args.max_words
    web2: set[str] | None = None
    if cap > 0 and Path("/usr/share/dict/words").exists():
        web2 = {
            w.strip().lower()
            for w in Path("/usr/share/dict/words").read_text(encoding="utf-8", errors="ignore").splitlines()
            if w.strip().isalpha()
        }
    candidates: list[tuple[str, str]] = []
    onion_dir = Path(args.onion_dir)
    for src_name in ("easy_en_lower.dict.yaml", "easy_en_upper.dict.yaml"):
        src = onion_dir / src_name
        if not src.exists():
            continue
        in_body = False
        for raw in src.read_text(encoding="utf-8-sig", errors="replace").splitlines():
            if not in_body:
                if raw.strip() == "...":
                    in_body = True
                continue
            if not raw or raw.startswith("#") or "\t" not in raw:
                continue
            text, code = raw.split("\t", 1)[:2]
            text, code = text.strip(), code.strip()
            if not text or not code or not text.isascii():
                continue
            if len(text) < 4 or (cap > 0 and len(text) > 12):
                continue
            if cap > 0:
                if not text.isalpha():
                    continue
                if web2 is not None and text.lower() not in web2:
                    continue
            elif not all(ch.isalpha() or ch in "-_'" for ch in text):
                continue
            # If this word has a canonical tech casing, skip the raw lowercase duplicate
            if code.lower() in TECH_CANONICAL and text.lower() == code.lower():
                continue
            candidates.append((text, code))

    if cap > 0:
        # Shorter everyday words first across ALL letters a-z (no A-D cutoff!)
        candidates.sort(key=lambda tc: (len(tc[0]), tc[0].lower()))
        candidates = candidates[:cap]
    for text, code in candidates:
        add(text, code)

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with out_path.open("w", encoding="utf-8") as fh:
        fh.write(
            "# Rime dictionary\n# encoding: utf-8\n"
            "# Clean inline English (len>=4, zero Bopomofo collisions, tech casing & typo auto-fix)\n"
            "---\nname: inline_en\nversion: \"2026.12.21\"\nsort: original\n"
            "use_preset_vocabulary: false\ncolumns:\n  - text\n  - code\n...\n"
        )
        for text, code in rows:
            fh.write(f"{text}\t{code}\n")
    print(f"Wrote {out_path} ({len(rows):,} entries, {out_path.stat().st_size/1024/1024:.2f} MB)")


if __name__ == "__main__":
    main()
