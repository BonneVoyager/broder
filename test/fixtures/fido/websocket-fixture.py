"""Local RFC 6455 fixture. Only synthetic frames; no TLS/trust override in FIDO."""
import base64
import hashlib
import http.server
import struct

class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *_):
        pass

    def do_GET(self):
        if self.path == '/redirect':
            self.send_response(302)
            self.send_header('Location', '/echo')
            self.send_header('Content-Length', '0')
            self.end_headers()
            return
        key = self.headers.get('Sec-WebSocket-Key', '')
        self.send_response(101)
        self.send_header('Upgrade', 'websocket')
        self.send_header('Connection', 'Upgrade')
        self.send_header('Sec-WebSocket-Accept', base64.b64encode(hashlib.sha1(
            (key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').encode()).digest()).decode())
        if self.path != '/missing-protocol' and self.headers.get('Sec-WebSocket-Protocol') == 'fido.cable':
            self.send_header('Sec-WebSocket-Protocol', 'fido.cable')
        self.end_headers()
        self.close_connection = True
        if self.path == '/text':
            self.wfile.write(b'\x81\x04text')
            self.wfile.flush()
            return
        while True:
            header = self.rfile.read(2)
            if len(header) != 2:
                return
            opcode, size = header[0] & 15, header[1] & 127
            if size == 126:
                size = struct.unpack('!H', self.rfile.read(2))[0]
            elif size == 127:
                size = struct.unpack('!Q', self.rfile.read(8))[0]
            if size > 4096:
                return
            mask = self.rfile.read(4) if header[1] & 128 else b'\0' * 4
            payload = bytes(b ^ mask[i % 4] for i, b in enumerate(self.rfile.read(size)))
            if opcode == 8:
                return
            if opcode == 2:
                # Deliver one binary message in two frames.
                half = len(payload) // 2
                self.wfile.write(bytes([2, half]) + payload[:half])
                self.wfile.write(bytes([128, len(payload) - half]) + payload[half:])
                self.wfile.flush()

server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler)
print(server.server_port, flush=True)
server.serve_forever()
