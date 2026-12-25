// Runs in the page, only after "Save Selection as Highlight" was chosen. Must be self-contained: it is copied into the page.
export function readSelection() {
  const sel = window.getSelection();
  if (!sel || sel.rangeCount === 0 || sel.isCollapsed) return null;
  const range = sel.getRangeAt(0);
  const text = sel.toString().trim();
  const around = (from) => {
    const r = document.createRange();
    r.selectNodeContents(document.body);
    if (from === 'before') r.setEnd(range.startContainer, range.startOffset);
    else r.setStart(range.endContainer, range.endOffset);
    const t = r.toString().replace(/\s+/g, ' ');
    return from === 'before' ? t.slice(-40) : t.slice(0, 40);
  };
  return { text: text.slice(0, 5000), prefix: around('before'), suffix: around('after') };
}
