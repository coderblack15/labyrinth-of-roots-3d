# Builds web/shell.html (the loading screen) from web/shell.src.html with the painting inlined,
# so the page needs no files beside the export. Run before build-web.sh exports.
import base64, pathlib
d = pathlib.Path(__file__).parent
img = base64.b64encode((d / "loading.webp").read_bytes()).decode()
(d / "shell.html").write_text((d / "shell.src.html").read_text().replace("@@IMG@@", img))
