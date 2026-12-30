"""Package the compiler map and matching sources for offline inspection."""
import json, sys
from pathlib import Path
root = Path(__file__).resolve().parent
out = Path(sys.argv[1]) if len(sys.argv)>1 else root.parent
mapping = json.loads((out/'Love Browser.app/Contents/Resources/LoveBrowser.love-map.json').read_bytes())
files = {}
for u in mapping['units']:
    for folder in ('browser','core','objc'):
        src = root / folder / Path(u['file']).name
        if src.is_file():
            files[u['file']] = src.read_text().splitlines()
            break
bundle = json.dumps({'map':mapping,'files':files,'example':json.loads(b'{"events":[]}')},separators=(',',':'),ensure_ascii=False)
page = (root/'lens.html').read_text().replace('__BUNDLE__',bundle.replace('<',r'\u003c'))
(out/'Love-Browser-Lens.html').write_text(page)
print(len(mapping['units']), 'compiler units.', len(files), 'source files.')
