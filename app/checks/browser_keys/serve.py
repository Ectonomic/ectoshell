#!/usr/bin/python3 -I
# The pages of browser_keys.sh, on 127.0.0.1 at a free port, which it writes to the file named by argument 2. Argument 1:
# the folder of pages. /slow answers only after 30 seconds (and then that there is no such page), so a page is seen
# loading (Escape stops it).
import http.server, pathlib, socketserver, sys, time, functools

class Pages(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/slow"):
            time.sleep(30)
        return super().do_GET()
    def log_message(self, *args):
        pass

class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    # (A page left before its answer came, as a stopped slow page is, is no fault.)
    def handle_error(self, request, client_address):
        pass

server = Server(("127.0.0.1", 0), functools.partial(Pages, directory=sys.argv[1]))
pathlib.Path(sys.argv[2]).write_text(str(server.server_address[1]))
server.serve_forever()
