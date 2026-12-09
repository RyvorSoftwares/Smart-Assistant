"""Private LAN gateway. No cloud fallback; no model-driven device actions."""
import base64
import concurrent.futures
import hmac
import io
import ipaddress
import json
import os
from pathlib import Path
import re
import secrets
import subprocess
import tempfile
import threading
import time
import urllib.request
import urllib.parse
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MAX_BODY = 2_000_000
MAX_AUDIO = 960_000
MAX_JOBS = 8
SAFE_DOMAINS = {"light", "switch", "sensor", "binary_sensor", "climate", "weather"}
CONTROL_DOMAINS = {"light", "switch"}
os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None

OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())

def local_url(value):
    u = urllib.parse.urlsplit(value)
    if u.scheme not in ("http", "https") or u.username or u.password or u.query or u.fragment or u.path not in ("", "/"):
        raise ValueError("Use a local HTTP(S) origin")
    try:
        address = ipaddress.ip_address(u.hostname)
    except ValueError:
        if u.hostname != "localhost":
            raise ValueError("Use a LAN IP address or localhost")
    else:
        if not (address.is_loopback or address in ipaddress.ip_network("10.0.0.0/8") or address in ipaddress.ip_network("172.16.0.0/12") or address in ipaddress.ip_network("192.168.0.0/16") or address in ipaddress.ip_network("fc00::/7")):
            raise ValueError("Non-local backend blocked")
    return value.rstrip("/")

def request_json(origin, path, data=None, token=None, timeout=15):
    headers = {"Accept": "application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    raw = None
    if data is not None:
        raw = json.dumps(data).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(origin + path, data=raw, headers=headers)
    with OPENER.open(req, timeout=timeout) as res:
        payload = res.read(2_000_001)
        if len(payload) > 2_000_000:
            raise ValueError("Backend response too large")
        return json.loads(payload)

def decode_audio(value):
    if not isinstance(value, str) or len(value) > 1_300_000:
        raise ValueError("Invalid recording")
    raw = base64.b64decode(value, validate=True)
    if len(raw) > MAX_AUDIO:
        raise ValueError("Recording too large")
    with wave.open(io.BytesIO(raw), "rb") as f:
        if f.getnchannels() != 1 or f.getsampwidth() != 2 or f.getframerate() != 16000 or f.getnframes() > 400000 or f.getnframes() < 1600:
            raise ValueError("Expected mono 16 kHz PCM WAV, 0.1–25 seconds")
    return raw

class Assistant:
    def __init__(self, cfg, ha_token, request=request_json):
        self.cfg = cfg
        self.ha_token = ha_token
        self.request = request
        self.ha_url = local_url(cfg["ha_url"])
        self.ollama_url = local_url(cfg["ollama_url"])
        self.entities = {}
        for name, entity in cfg.get("entities", {}).items():
            key = name.strip().lower()
            if not key or key in self.entities or not re.fullmatch(r"[a-z_]+\.[a-z0-9_]+", entity) or entity.split(".")[0] not in SAFE_DOMAINS:
                raise ValueError("Invalid entity allowlist")
            self.entities[key] = entity
        if len(self.entities) > 24:
            raise ValueError("Maximum 24 dashboard entities")
        self.whisper = None

    def ha(self, path, data=None):
        if not self.ha_token:
            raise ValueError("Home Assistant not configured")
        return self.request(self.ha_url, "/api/" + path, data, self.ha_token)

    def state(self, name):
        entity = self.entities[name]
        obj = self.ha("states/" + entity)
        attrs = obj.get("attributes", {})
        return {"name": name, "state": str(obj.get("state", "unknown"))[:120], "unit": str(attrs.get("unit_of_measurement", ""))[:20], "controllable": entity.split(".")[0] in CONTROL_DOMAINS}

    def dashboard(self):
        rows = []
        for name in self.entities:
            try:
                rows.append(self.state(name))
            except Exception:
                rows.append({"name": name, "state": "unavailable", "unit": "", "controllable": False})
        return rows

    def control(self, name, action):
        entity = self.entities.get(name)
        if not entity or entity.split(".")[0] not in CONTROL_DOMAINS or action not in ("on", "off"):
            raise ValueError("Action not allowed")
        self.ha("services/" + entity.split(".")[0] + "/turn_" + action, {"entity_id": entity})
        return "Requested " + name + " " + action + "."

    def reply(self, text):
        cleaned = text.strip().lower().rstrip(".!?")
        if cleaned in ("what time is it", "what is the time"):
            return time.strftime("It is %H:%M.")
        match = re.fullmatch(r"(?:please )?turn (on|off) (?:the )?(.+)", cleaned)
        if match:
            try:
                return self.control(match[2], match[1])
            except Exception:
                return "That device is not available or the action failed. Check Home Assistant."
        match = re.fullmatch(r"(?:status of|status|what is the status of) (?:the )?(.+)", cleaned)
        if match:
            if match[1] not in self.entities:
                return "That device is not configured."
            row = self.state(match[1])
            return f"{row['name']}: {row['state']} {row['unit']}".strip()
        result = self.request(self.ollama_url, "/api/generate", {
            "model": self.cfg["ollama_model"], "stream": False,
            "system": "You are a concise offline home assistant. You cannot operate devices. Do not claim to have performed actions. For device control suggest 'turn on NAME', 'turn off NAME' or 'status NAME'.",
            "prompt": text, "options": {"num_predict": 160, "num_ctx": 2048}
        }, timeout=90)
        return str(result["response"]).strip()[:1000] or "I have no answer."

    def transcribe(self, raw):
        from faster_whisper import WhisperModel
        model_path = Path(self.cfg["whisper_model"])
        if not model_path.is_dir():
            raise ValueError("Install the local Whisper model first")
        if self.whisper is None:
            self.whisper = WhisperModel(str(model_path), device="cpu", compute_type="int8", local_files_only=True)
        segments, _ = self.whisper.transcribe(io.BytesIO(raw), language="en", beam_size=1, vad_filter=True)
        return " ".join(s.text.strip() for s in segments).strip()[:1000]

    def speak(self, text):
        model = self.cfg.get("piper_model")
        if not model or not Path(model).is_file():
            return None
        try:
            with tempfile.TemporaryDirectory() as directory:
                out = Path(directory) / "speech.wav"
                subprocess.run([self.cfg.get("piper_executable", "piper"), "--model", model, "--output_file", str(out)], input=text.encode(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20, check=True)
                if out.stat().st_size <= 1_000_000:
                    return base64.b64encode(out.read_bytes()).decode()
        except (OSError, subprocess.SubprocessError):
            pass
        return None

    def run(self, body):
        kind = body.get("kind")
        if kind == "dashboard":
            return {"devices": self.dashboard()}
        if kind == "control":
            reply = self.control(body["name"], body["action"])
            return {"reply": reply, "devices": self.dashboard()}
        if kind == "voice":
            text = self.transcribe(decode_audio(body.get("audio")))
        elif kind == "text":
            text = body.get("text")
            if not isinstance(text, str) or not 1 <= len(text.strip()) <= 1000:
                raise ValueError("Invalid text")
        else:
            raise ValueError("Invalid job")
        reply = self.reply(text) if text else "I didn't hear anything. Please try again."
        result = {"transcript": text, "reply": reply}
        audio = self.speak(reply)
        if audio:
            result["audio"] = audio
        return result

class Jobs:
    def __init__(self, assistant):
        self.assistant = assistant
        self.pool = concurrent.futures.ThreadPoolExecutor(max_workers=1)
        self.lock = threading.Lock()
        self.items = {}

    def submit(self, body):
        with self.lock:
            now = time.monotonic()
            self.items = {k:v for k,v in self.items.items() if not v[1].done() or now-v[0] < 180}
            if len(self.items) >= MAX_JOBS:
                # Evict the oldest completed result before refusing a busy queue.
                done = [k for k,v in self.items.items() if v[1].done()]
                if not done:
                    raise ValueError("Assistant busy")
                del self.items[done[0]]
            key = secrets.token_hex(16)
            self.items[key] = (now, self.pool.submit(self.assistant.run, body))
            return key

    def get(self, key):
        with self.lock:
            item = self.items.get(key)
        if item is None:
            return None
        future = item[1]
        if not future.done():
            return {"status": "pending"}
        try:
            return {"status": "done", "result": future.result()}
        except Exception:
            return {"status": "error", "message": "Local operation failed; check configured services and models."}

def handler(jobs, token):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass  # Never log transcripts, audio, or tokens.

        def send_json(self, status, data):
            raw = json.dumps(data).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(raw)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(raw)

        def authorized(self):
            value = self.headers.get("Authorization", "")
            return hmac.compare_digest(value.encode(), ("Bearer " + token).encode())

        def do_POST(self):
            if not self.authorized():
                return self.send_json(401, {"error": "unauthorized"})
            if self.path != "/jobs":
                return self.send_json(404, {"error": "not found"})
            try:
                self.connection.settimeout(10)
                size = int(self.headers.get("Content-Length", "0"))
                if not 0 < size <= MAX_BODY:
                    raise ValueError("body")
                body = json.loads(self.rfile.read(size))
                if not isinstance(body, dict) or body.get("kind") not in ("text", "voice", "dashboard", "control"):
                    raise ValueError("job")
                key = jobs.submit(body)
            except (ValueError, OSError):
                return self.send_json(400, {"error": "invalid request or busy"})
            self.send_json(202, {"job": key})

        def do_GET(self):
            if not self.authorized():
                return self.send_json(401, {"error": "unauthorized"})
            match = re.fullmatch(r"/jobs/([0-9a-f]{32})", self.path)
            if not match:
                return self.send_json(404, {"error": "not found"})
            result = jobs.get(match[1])
            self.send_json(200 if result else 404, result or {"error": "unknown job"})
    return Handler

def main():
    cfg = json.loads(Path(os.environ.get("SMART_CONFIG", "config.json")).read_text())
    token = os.environ["SMART_TOKEN"]
    if len(token) < 32 or not token.isascii() or any(c.isspace() for c in token):
        raise ValueError("Generate a random SMART_TOKEN of at least 32 characters")
    assistant = Assistant(cfg, os.environ.get("HA_TOKEN"))
    server = ThreadingHTTPServer((cfg.get("bind", "127.0.0.1"), cfg.get("port", 8765)), handler(Jobs(assistant), token))
    print("Smart Assistant gateway listening; keep it private and use a trusted TLS reverse proxy.")
    server.serve_forever()

if __name__ == "__main__":
    main()
