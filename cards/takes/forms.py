"""A tutorial's forms as a file of ready top-level forms, for a take: the top-level forms and
those inside each (comment ...), in order, without comments.
  forms.py <tutorial.jank> <demo.jank>     writes the demo file, prints lines over 86 columns
forms(path) -> the forms' texts."""
import sys

OPEN, CLOSE = "([{", ")]}"


def scan(text, at, end):
    """The forms between `at` and `end`: (start, stop) of each, comments skipped."""
    found = []
    while at < end:
        ch = text[at]
        if ch in " \t\n,":
            at += 1
        elif ch == ";":
            while at < end and text[at] != "\n": at += 1
        else:
            stop = form_end(text, at)
            found.append((at, stop))
            at = stop
    return found


def form_end(text, at):
    """Where the form starting at `at` ends."""
    ch = text[at]
    if ch in "'`~@^#" and not text.startswith('#"', at) and not text.startswith("#{", at) and not text.startswith("#(", at):
        # A prefix (quote, deref, metadata, #' ...): it and the form after it.
        at += 1
        while text[at] in " \t\n": at += 1
        if ch == "^":  # metadata, then the form it is on
            at = form_end(text, at)
            while text[at] in " \t\n": at += 1
        return form_end(text, at)
    if ch == "#": at += 1; ch = text[at]
    if ch == '"':
        at += 1
        while text[at] != '"':
            at += 2 if text[at] == "\\" else 1
        return at + 1
    if ch in OPEN:
        depth, at = 1, at + 1
        while depth:
            c = text[at]
            if c == '"': at = form_end(text, at); continue
            if c == ";":
                while text[at] != "\n": at += 1
                continue
            if c == "\\": at += 2; continue
            if c in OPEN: depth += 1
            elif c in CLOSE: depth -= 1
            at += 1
        return at
    while at < len(text) and text[at] not in " \t\n,;)]}": at += 1
    return at


def without_comments(source):
    """A form's text without its comments (a `;` to its line's end), as lines; the lines left
    empty are gone."""
    out, i, in_string = "", 0, False
    while i < len(source):
        c = source[i]
        if in_string:
            out += c
            if c == "\\": out += source[i + 1]; i += 1
            elif c == '"': in_string = False
        elif c == '"': in_string = True; out += c
        elif c == "\\": out += source[i:i + 2]; i += 1
        elif c == ";":
            while i < len(source) and source[i] != "\n": i += 1
            continue
        else: out += c
        i += 1
    return [line.rstrip() for line in out.split("\n") if line.strip()]


def without_docstring(text, a, b):
    """An ns form's text without its docstring (words on screen in a take)."""
    parts = scan(text, a + 1, b - 1)
    if len(parts) > 2 and text[parts[2][0]] == '"':
        cut_from = text.rfind("\n", 0, parts[2][0])
        return text[a:cut_from] + text[parts[2][1]:b]
    return text[a:b]


def forms(path):
    text = open(path).read()
    found = []
    for start, stop in scan(text, 0, len(text)):
        inside = text[start:stop]
        if inside.startswith("(comment"):
            spans = scan(text, start + len("(comment"), stop - 1)
        else:
            spans = [(start, stop)]
        for a, b in spans:
            column = a - (text.rfind("\n", 0, a) + 1)
            source = without_docstring(text, a, b) if text.startswith("(ns ", a) else text[a:b]
            lines = without_comments(source)
            found.append("\n".join([lines[0]] + [l[column:] if l[:column].strip() == "" else l for l in lines[1:]]))
    return found


if __name__ == "__main__":
    all_forms = forms(sys.argv[1])
    open(sys.argv[2], "w").write("\n\n".join(all_forms) + "\n")
    wide = [(len(l), l) for f in all_forms for l in f.split("\n") if len(l) > 86]
    starts = [f.split("\n")[0][:60] for f in all_forms if f[0] not in OPEN]
    print(len(all_forms), "forms;", len(wide), "lines over 86 columns;", len(starts), "not starting with a bracket")
    for n, l in wide: print("  wide", n, l[:70])
    for f in starts: print("  start", f)
