// Loaded only in the counting pass, never in timed microbenchmarks.
(() => {
  const kinds = new WeakMap(), labels = new WeakMap()
  const rowProps = new WeakMap()
  globalThis.benchRowProps = node => rowProps.get(node)
  const empty = () => ({ create: 0, insert: 0, remove: 0, unlisten: 0, label: 0, sameLabel: 0, checked: 0, slider: 0, props: 0, propsBytes: 0 })
  let stats = empty()
  let encoder // The bundle installs the TextEncoder polyfill before mounting.
  const { __suCreate, __suInsert, __suRemove, __suSet, __suListen } = globalThis
  globalThis.__suCreate = (kind, value) => {
    const n = __suCreate(kind, value)
    kinds.set(n, kind); stats.create++
    return n
  }
  globalThis.__suSet = (n, key, value) => {
    if (key === 'props') {
      stats.props++; stats.propsBytes += (encoder ??= new TextEncoder()).encode(value).byteLength
      if (kinds.get(n) === 'custom:NotebookTaskRow') rowProps.set(n, value)
    } else if (kinds.get(n) === 'label' && key === 'value') {
      stats.label++; if (labels.get(n) === value) stats.sameLabel++; labels.set(n, value)
    } else if (key === 'checked') stats.checked++
    else if (kinds.get(n) === 'slider' && key === 'value') stats.slider++
    __suSet(n, key, value)
  }
  globalThis.__suInsert = (p, n, before) => { stats.insert++; __suInsert(p, n, before) }
  globalThis.__suRemove = n => { stats.remove++; __suRemove(n) }
  globalThis.__suListen = (n, cb) => { if (cb === null) stats.unlisten++; __suListen(n, cb) }
  globalThis.takeCounts = () => { const result = Object.values(stats).join(','); stats = empty(); return result }
})();
