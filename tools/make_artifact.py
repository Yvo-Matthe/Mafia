#!/usr/bin/env python3
"""Turn the Web export (export/web) into files that can be a Claude artifact.

Claude artifacts only serve some file types and at most 32 MiB a file, so the
engine (index.wasm, 35 MB) and game data (index.pck) are stored gzipped as
base64 text (index.wasm.txt / index.pck.txt). A small script added to
index.html unpacks them when the engine asks for them.

    godot --headless --export-release "Web" export/web/index.html
    python3 tools/make_artifact.py [export/web] [export/artifact]
"""
import base64, gzip, pathlib, re, shutil, sys

SHIM = r"""		<script>
// The engine and game files are stored as gzipped base64 text (artifact file
// types and size limits); unpack them when the engine asks for them.
(function () {
	const realFetch = window.fetch.bind(window);
	window.fetch = async function (url, init) {
		const u = typeof url === 'string' ? url : (url && url.url) || '';
		const m = /index\.(wasm|pck)(\?|$)/.exec(u);
		if (!m) return realFetch(url, init);
		const r = await realFetch(u.replace('index.' + m[1], 'index.' + m[1] + '.txt'), init);
		if (!r.ok) return r;
		const bin = atob((await r.text()).trim());
		const bytes = new Uint8Array(bin.length);
		for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
		const ds = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'));
		const buf = await new Response(ds).arrayBuffer();
		const type = m[1] === 'wasm' ? 'application/wasm' : 'application/octet-stream';
		return new Response(buf, { status: 200, headers: { 'Content-Type': type, 'Content-Length': String(buf.byteLength) } });
	};
})();
		</script>
"""
SEARCH = ('<meta name="claude:search" content="A top-down real-time strategy game about rival crime families '
          'taking over a city block by block. Hire gangsters, run rackets, bribe the police and fight computer '
          'families. Drawn city map with a menu bar, minimap and hiring panel.">')


def main() -> None:
    src = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "export/web")
    out = pathlib.Path(sys.argv[2] if len(sys.argv) > 2 else "export/artifact")
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    for name in ("index.js", "index.audio.worklet.js", "index.png"):
        shutil.copy(src / name, out / name)
    for name in ("index.wasm", "index.pck"):
        packed = base64.b64encode(gzip.compress((src / name).read_bytes(), 9))
        (out / (name + ".txt")).write_bytes(packed)
    html = (src / "index.html").read_text()
    html = re.sub(r'\s*<link[^>]*(-gd-engine-icon|apple-touch-icon)[^>]*/>', "", html)
    html = html.replace("</title>", "</title>\n\t\t" + SEARCH, 1)
    html = html.replace('\t\t<script src="index.js"></script>', SHIM + '\t\t<script src="index.js"></script>', 1)
    (out / "index.html").write_text(html)
    for f in sorted(out.iterdir()):
        print(f"{f.stat().st_size:>10}  {f}")


if __name__ == "__main__":
    main()
