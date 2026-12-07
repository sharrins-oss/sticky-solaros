# imp_split.py : step 2b of on-device book import (MicroPython on SolarOS).
# Lua can only read the first 64KB of a file, so big files are cut here into pieces, then the Lua
# converter is started. Run by /go/unzip.sh after the unzips.
#   - big xml/html files inside an unzipped epub or docx: <name>.p1, <name>.p2 ... (cut after a closing
#     paragraph tag, e.g. </p> for epub, </w:p> for docx)
#   - txt / md files from /inbox: copied to /ep/<n>/src.p1, src.p2 ... (cut at a blank line)
import solaros

LIMIT = 60000      # files bigger than this get split
BLOCK = 40000      # piece size target
EXT = (".html", ".xhtml", ".htm", ".xml")


def walk(path, out):
    cursor = None
    while True:
        page = solaros.storage.scandir(path, cursor, 64)
        for e in page["entries"]:
            p = path + "/" + e["name"]
            if e.get("is_dir"):
                walk(p, out)
            else:
                out.append((p, e.get("size", 0)))
        cursor = page.get("next_cursor")
        if cursor is None:
            break


def cut_markup(buf):
    best = -1
    for tag in (b"</p>", b"</w:p>", b"</div>", b"<br/>", b"</h1>", b"</h2>", b"</li>"):
        i = buf.rfind(tag)
        if i >= 0 and i + len(tag) > best:
            best = i + len(tag)
    if best <= 0:
        i = buf.rfind(b"\n")
        best = i + 1 if i > 0 else -1
    if best <= 0:
        i = buf.rfind(b">")
        best = i + 1 if i > 0 else len(buf)
    return best


def cut_text(buf):
    best = -1
    for sep in (b"\n\n", b"\n\r\n"):
        i = buf.rfind(sep)
        if i >= 0 and i + len(sep) > best:
            best = i + len(sep)
    if best <= 0:
        i = buf.rfind(b"\n")
        best = i + 1 if i > 0 else -1
    if best <= 0:
        i = buf.rfind(b" ")
        best = i + 1 if i > 0 else len(buf)
    return best


def split_file(path, out_base, cut):
    n = 0
    carry = b""
    with open(path, "rb") as src:
        while True:
            more = src.read(BLOCK)
            buf = carry + more
            if not more:
                if buf:
                    n += 1
                    with open(out_base + ".p%d" % n, "wb") as o:
                        o.write(buf)
                break
            c = cut(buf)
            n += 1
            with open(out_base + ".p%d" % n, "wb") as o:
                o.write(buf[:c])
            carry = buf[c:]
    return n


def read_list():
    items = []
    try:
        with open("/ep/list.txt", "r") as f:
            txt = f.read()
    except OSError as e:
        print("split: no /ep/list.txt:", e)
        return items
    for line in txt.split("\n"):
        parts = line.strip().split("\t")
        if len(parts) >= 3:
            items.append((parts[0], parts[1], parts[2]))
    return items


def main():
    for n, name, kind in read_list():
        if kind in ("txt", "md"):
            try:
                k = split_file("/inbox/" + name, "/ep/" + n + "/src", cut_text)
                print("text %s: %d pieces" % (name, k))
            except OSError as e:
                print("split: cannot read /inbox/%s: %s" % (name, e))
    files = []
    try:
        walk("/ep", files)
    except OSError as e:
        print("split: cannot read /ep:", e)
    done = 0
    for path, size in files:
        low = path.lower()
        if size > LIMIT and low.endswith(EXT):
            n = split_file(path, path, cut_markup)
            print("split %s into %d parts" % (path.split("/")[-1], n))
            done += 1
    print("split done (%d big files). Converting..." % done)
    try:
        solaros.apps.launch("lua", ["/imp_conv.lua"])
    except Exception as e:
        print("could not start lua (%s). Run:  lua /imp_conv.lua" % e)


main()
