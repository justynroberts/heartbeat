"""Minimal stand-in for the webhook and executions endpoints used by bin/heartbeat."""
import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlparse


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, code, body):
        data = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def authorised(self):
        return self.headers.get("X-Rundeck-Auth-Token") == "test-token"

    def do_GET(self):
        url = urlparse(self.path)
        query = parse_qs(url.query)
        if url.path == "/up":
            return self.reply(200, {})
        if not self.authorised():
            return self.reply(403, {"error": True, "errorCode": "unauthorized"})
        if url.path.endswith("/executions"):
            job = query.get("jobExactFilter", [""])[0]
            windowed = "recentFilter" in query
            total = 0 if (windowed and job.endswith("-dead")) else 2
            date = "2026-01-01T00:00:00Z" if job.endswith("-dead") else "2026-01-02T00:00:00Z"
            executions = [{"id": 1, "date-started": {"unixtime": 1, "date": date},
                           "date-ended": {"unixtime": 2, "date": date}}] if total else []
            return self.reply(200, {"paging": {"count": len(executions), "total": total,
                                               "offset": 0, "max": 1},
                                    "executions": executions})
        if url.path.endswith("/jobs"):
            return self.reply(200, [{"id": "job-1", "name": "Heartbeat Check"}])
        self.reply(404, {})

    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        path = urlparse(self.path).path
        if path.endswith("/webhook/open"):
            return self.reply(200, {"jobId": "j", "executionId": "1"})
        if path.endswith("/webhook/secure"):
            if self.headers.get("Authorization") == "s3cret":
                return self.reply(200, {"jobId": "j", "executionId": "2"})
            return self.reply(400, {"err": "Failed webhook authorization"})
        if path.endswith("/webhook/busy"):
            return self.reply(400, {"err": "Error attempting to run job: Limit of running executions has been reached."})
        if path.endswith("/job/job-1/run") and self.authorised():
            return self.reply(200, {"id": 42, "permalink": "http://mock/project/demo/execution/show/42",
                                    "job": {"permalink": "http://mock/project/demo/job/show/job-1"}})
        self.reply(404, {})


if __name__ == "__main__":
    HTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
