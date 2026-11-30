# bake_roku.py: render the Roku app's images with the browser prototype's own renderer.
# Serves poc/ on :8766, opens poc/index.html?bake=roku&seeds=... in headless Chrome; the page (poc/bake_roku.js)
# POSTs each image / the metadata back here and they're written into roku/images/.
#   python3 tools/bake_roku.py [seed1,seed2,...]        (LOOK=reef python3 tools/bake_roku.py for the original look)
import http.server, socketserver, threading, subprocess, sys, os, base64, urllib.parse, shutil, time
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
POC = os.path.join(ROOT, 'poc'); OUT = os.path.join(ROOT, 'roku', 'images')
SEEDS = sys.argv[1] if len(sys.argv) > 1 else '6797,81645'  # together these show all eight easter eggs
# look preset (poc/index.html LOOKS): clear = open water, crisp, bigger fish (default); reef = the original deep-reef look
LOOK = os.environ.get('LOOK', 'clear')
CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
done = threading.Event(); saved = []

class H(http.server.SimpleHTTPRequestHandler):
    def __init__(s, *a, **k): super().__init__(*a, directory=POC, **k)
    def log_message(s, *a): pass
    def end_headers(s): s.send_header('Cache-Control', 'no-store'); super().end_headers()
    def do_POST(s):
        u = urllib.parse.urlparse(s.path); q = urllib.parse.parse_qs(u.query)
        body = s.rfile.read(int(s.headers.get('Content-Length', 0)))
        if u.path == '/__save':
            name = os.path.basename(q['name'][0]); data = body
            if body.startswith(b'data:'): data = base64.b64decode(body.split(b',', 1)[1])
            open(os.path.join(OUT, name), 'wb').write(data); saved.append((name, len(data)))
        elif u.path == '/__log': print('page:', body.decode(errors='replace'), flush=True)
        elif u.path == '/__done': done.set()
        s.send_response(200); s.end_headers(); s.wfile.write(b'ok')

if not os.environ.get('BAKE_EXTRA'):
    if os.path.isdir(OUT): shutil.rmtree(OUT)
os.makedirs(OUT, exist_ok=True)
socketserver.ThreadingTCPServer.allow_reuse_address = True
srv = socketserver.ThreadingTCPServer(('127.0.0.1', 8766), H); threading.Thread(target=srv.serve_forever, daemon=True).start()
prof = '/tmp/bake_roku_chrome'; shutil.rmtree(prof, ignore_errors=True)
t0 = time.time()
ch = subprocess.Popen([CHROME, '--headless=new', '--disable-gpu', '--window-size=1920,1080', f'--user-data-dir={prof}',
                       f'http://127.0.0.1:8766/index.html?bake=roku&seeds={SEEDS}&look={LOOK}'+os.environ.get('BAKE_EXTRA',''), '--remote-debugging-port=0'],
                      stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
ok = done.wait(1800); ch.kill(); srv.shutdown()
tot = sum(n for _, n in saved)
print(('done' if ok else 'TIMED OUT'), f'{len(saved)} files, {tot/1e6:.1f} MB, {time.time()-t0:.0f}s')
sys.exit(0 if ok else 1)
