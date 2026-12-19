'use strict'
const fs = require('node:fs/promises')
const limit = 8 * 1024 * 1024
const plain = s => typeof s === 'string' && s.trim() && !/[\x00-\x1f\[\]<>\u2028\u2029]/u.test(s) &&
  !/^[;*@_&%]/u.test(s.trimStart())

function compile(pack) {
  if (pack?.version !== 1 || !Array.isArray(pack.entries) ||
      !['original', 'PingFang SC', 'Songti SC'].includes(pack.font))
    throw Error('请检查版本、字体和 entries 数组')
  const files = new Map()
  for (const [i, e] of pack.entries.entries()) {
    const fail = () => { throw Error('请检查第 ' + (i + 1) + ' 条的路径、行号、原文、译文或重复项') }
    if (!e || typeof e.file !== 'string' || !/^data\/scenario\/.+\.ks$/i.test(e.file) ||
        e.file.split('/').some(s => !s || s === '..' || s === '.') ||
        !Number.isSafeInteger(e.line) || e.line < 1 || !plain(e.source) ||
        (e.target !== '' && !plain(e.target))) fail()
    if (!files.has(e.file)) files.set(e.file, new Map())
    const lines = files.get(e.file)
    if (!lines.has(e.line)) lines.set(e.line, new Map())
    const pairs = lines.get(e.line)
    if (pairs.has(e.source)) fail()
    pairs.set(e.source, e.target)
  }
  let ui
  if (pack.ui !== undefined) {
    if (!pack.ui || typeof pack.ui !== 'object' || Array.isArray(pack.ui)) throw Error('请检查 ui 对象')
    const {word, ids, ...rest} = pack.ui
    if (Object.keys(rest).length) throw Error('请检查 ui 对象')
    ui = {}
    for (const [name, map] of Object.entries({word, ids})) {
      if (map === undefined) continue
      if (!map || typeof map !== 'object' || Array.isArray(map)) throw Error('请检查 ui.' + name)
      ui[name] = {}
      for (const [key, value] of Object.entries(map)) {
        if (!/^[A-Za-z0-9_.-]+$/.test(key) || typeof value !== 'string' ||
            !value.trim() || value.length > 2000)
          throw Error('请检查 ui.' + name + ' 的条目')
        ui[name][key] = value
      }
    }
    if (!ui.word && !ui.ids) ui = undefined
  }
  return {files, font:pack.font, ...(ui ? {ui} : {})}
}

async function load(file) {
  const stat = await fs.lstat(file)
  if (!stat.isFile() || stat.size > limit) throw Error('语言包须为 8 MiB 以内的普通文件')
  return compile(JSON.parse(await fs.readFile(file, 'utf8')))
}

// Only literal display attributes. Never search for attributes inside another value.
function label(tag, pairs) {
  const match = /^(?:\[|@)(glink|glink_ex|ptext|button|notice|mtext|tb_ptext_show|edit)\s/i.exec(tag)
  if (!match || !pairs) return tag
  const attr = /\s+([\w-]+)\s*=\s*("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[^\s"'\]]+)/y
  const edits = []
  let i = match[0].length - 1
  while (i < tag.length) {
    attr.lastIndex = i
    const m = attr.exec(tag)
    if (!m) {
      if (!/^\s*\]?\s*$/.test(tag.slice(i))) return tag
      break
    }
    i = attr.lastIndex
    const [,key,value] = m
    const kind = match[1].toLowerCase()
    if ((key === 'text' || (key === 'hint' && kind === 'button') ||
         (key === 'initial' && kind === 'edit')) &&
        /^["']/.test(value) && !/\\/.test(value)) {
      const source = value.slice(1,-1)
      if (plain(source)) edits.push([i-value.length+1,i-1,source])
    }
  }
  for (const [start,end,source] of edits.reverse()) {
    const target = pairs.get(source)
    if (target && !/["'\\=&%]/.test(target)) tag = tag.slice(0,start)+target+tag.slice(end)
  }
  return tag
}

// A quoted condition can contain comparisons and array indices.
function parts(s) {
  const result = []
  let start = 0, quote = '', depth = 0
  for (let i=0; i<s.length; i++) {
    const c = s[i]
    if (quote) {
      if (c === '\\') i++
      else if (c === quote) quote = ''
    } else if (depth && (c === '"' || c === "'")) quote = c
    else if (c === '[') {
      if (!depth++) {
        result.push(s.slice(start,i))
        start = i
      }
    } else if (c === ']') {
      if (!depth) return null
      if (!--depth) {
        result.push(s.slice(start,i+1))
        start = i+1
      }
    } else if (!depth && (c === '<' || c === '>')) return null
  }
  if (depth) return null
  result.push(s.slice(start))
  return result
}

// Narrow display-only concatenations: a literal label, a numeric field and optional units.
// Keep identifiers, operators, indices, delimiters and spacing byte-for-byte.
function display(raw,pairs,refs,rules) {
  const m = /^\s*(f\.[\wぁ-龥ー]+)\s*=\s*(['"])([^'"\\\r\n]+)\2\s*\+\s*(f\.[\wぁ-龥ー]+(?:\[\d+\]\.my_kazu)?)((?:\s*\+\s*(?:'[^'\\]*'|"[^"\\]*"))*)\s*;\s*$/u.exec(raw)
  if (!m || !(refs.has(m[1]) || rules?.has(m[1].slice(2)))) return raw
  if (!m[1].endsWith('表示') && !m[4].endsWith('表示') && !/['"]％['"]/.test(m[5])) return raw
  return raw.replace(/(['"])([^'"\\]*)\1/g,(literal,q,body)=>{
    const source = body.trim().replace(/[（(]$/,'').trimEnd()
    if (!plain(source)) return literal
    const target = pairs.get(source)
    if (!target || /["'\\`$]/.test(target) || !plain(target)) return literal
    return q + body.replace(source,()=>target) + q
  })
}

// Only literal title fragments from this game's dedicated title script.
function titleFragment(raw,pairs) {
  const match = /^(\s*f\.Oni_Name[123]\s*=\s*")([^"\\\r\n]+)("\s*;?\s*)$/u.exec(raw)
  if (!match) return raw
  const target = pairs.get(match[2])
  if (!plain(target) || /["'\\`$]/.test(target)) return raw
  return match[1]+target+match[3]
}

// Match only reviewed display assignments. No expression evaluation or rewriting
// of conditions, numerical fields, padding or percentage suffixes.
const displayAssignments = new Map([
  ['data/scenario/Main_Sta.ks', new Map(['Sys_Youbi_Hyouji','Sys_Jikan_Hyouji','Sys_Seiri_Hyouji'].map(key=>[key,'literal']))],
  ['data/scenario/__Main_friday.ks', new Map([['Gohan','literal']])],
  ['data/scenario/__Main_Furo.ks', new Map([['えっち','percent']])],
  ['data/scenario/__Main_SkinShip.ks', new Map([['えっち','percent']])],
  ['data/scenario/_Buy_Fuzoku.ks', new Map([['エロ技を教えて','i'],['精力増強したい','j']])],
  ['data/scenario/__Main_Drink.ks', new Map([['ジュース表示','literal']])],
  ['data/scenario/Tre_Bar.ks', new Map([['結果表示','literal']])],
  ['data/scenario/Tre_Select.ks', new Map([['ライブカウント','weeks']])]
])

function assignment(raw, pairs, rules) {
  const m = /^(\s*\[eval\s+exp="\s*f\.([\wぁ-龥]+)\s*=\s*')([^'"\\\r\n]+)'(?:\s*\+\s*f\.([ij])\s*\+\s*'(％|週)')?\s*"\s*\]\s*$/u.exec(raw)
  if (!m) return raw
  const [,prefix,key,body,field,unit] = m
  const mode = rules.get(key)
  if (!mode) return raw
  if (mode === 'weeks' ? field !== 'i' || unit !== '週' :
      mode === 'i' || mode === 'j' ? field !== mode || unit !== '％' : field !== undefined) return raw
  if (mode === 'percent' && !/\s+(?:100|0)％$/.test(body)) return raw
  const source = (mode === 'percent' ? body.replace(/\s+(?:100|0)％$/, '') : body).trimEnd()
  function translate(s) {
    const target = pairs.get(s)
    return plain(target) && !/["'\\`$&=%]/.test(target) ? target : s
  }
  const tail = raw.slice(prefix.length+source.length)
  return prefix + translate(source) + (mode === 'weeks' ? tail.replace("'週'",()=>"'"+translate(unit)+"'") : tail)
}

// Data-only fields in the reviewed game scripts. All expressions remain opaque.
const randomFiles = new Set(['__Main_Furo_Shori.ks','__Main_SkinShip_Shori.ks'].map(n=>'data/scenario/'+n))
const hintFiles = new Set(['__Main_Night_Back_H.ks','__Main_Night_Seijoui_H.ks'].map(n=>'data/scenario/'+n))

function fieldTarget(source,pairs) {
  if (!plain(source)) return source
  const target=pairs.get(source)
  return plain(target) && !/["'\\`$&=]/.test(target) ? target : source
}

function literalField(raw,pairs,pattern) {
  const m=pattern.exec(raw)
  if (!m) return raw
  const source=m[2].trim()
  const target=fieldTarget(source,pairs)
  const start=m[1].length+m[2].indexOf(source)
  return raw.slice(0,start)+target+raw.slice(start+source.length)
}

function tableField(raw,pairs,table) {
  switch(table) {
    case 'serifu_list':
    case 'kouka_list':
      return literalField(raw,pairs,/^(\s*")([^"\\]+)"\s*,?\s*$/)
    case 'Item':
    case 'my_Item':
      return literalField(raw,pairs,/^(\s*"(?:name|memo)"\s*:\s*")([^"\\]+)"\s*,?\s*$/)
    case 'talks':
      return literalField(raw,pairs,/^(\s*\{\s*id:\s*\d+,\s*title:\s*')([^'\\]+)'\s*,\s*text:/)
    case 'Kaihatu':
    case 'Sex_Count':
      return literalField(raw,pairs,/^(\s*\{\s*id:\s*\d+,\s*name:\s*')([^'\\]+)'\s*,/)
    default: return raw
  }
}

function specialField(raw,pairs,file) {
  if (hintFiles.has(file)) {
    const m=/^(\s*\[eval\s+exp="f\.コンドーム残\s*=\s*')([^'"()（\\]+)（(残)('\s*\+\s*f\.my_Item\[4\]\.my_kazu\s*\+\s*'）'\s*\+\s*f\.Sys_Seiri_Hyouji"\s*\]\s*)$/.exec(raw)
    if (!m) return raw
    return m[1]+fieldTarget(m[2],pairs)+'（'+fieldTarget(m[3],pairs)+m[4]
  }
  // Preserve the original tag terminator, including the missing outer quote.
  if (file==='data/scenario/__Main_Night_Word.ks' || file==='data/scenario/H_Kaihatu_Upshori.ks')
    return literalField(raw,pairs,/^(\s*\[eval\s+exp="f\.アップ宣言\s*=\s*f\.Kaihatu\[(?:3|f\.i)\]\.name\s*\+\s*')([^'"\\+]+)(?:\+[12])?'"?\]\s*$/)
  if (file==='data/scenario/__Main_Kyuuka.ks')
    return literalField(raw,pairs,/^(\s*\[tb_autosave\s+title=")([^"\\]+)"\s*\]\s*$/)
  if (file==='data/scenario/_Buy_Item.ks')
    return literalField(raw,pairs,/^(\s*f\.アイテム名\[i\]\s*=\s*`\$\{name\}\$\{price\})(円)\$\{f\.所持数\[i\]\}`;\s*$/)
  return raw
}

function apply(text, lines, file = '') {
  const rules = displayAssignments.get(file)
  const refs = new Set(Array.from(text.matchAll(/^\s*(?:\[|@)(?:glink|glink_ex|ptext|tb_ptext_show)\s+[^\r\n]*?\btext\s*=\s*["']&(f\.[\wぁ-龥ー]+)["']/gmu),m=>m[1]))
  let end = null, script = false, n = 0, table = null
  return text.replace(/[^\r\n]*(?:\r\n|\r|\n|$)/g, raw => {
    const pairs = lines.get(++n)
    const s = raw.trim()
    if (end) {
      if (end.test(s)) { end = null; script = false; table = null; return raw }
      if (!script) return raw
      if (file === 'data/scenario/_Array_.ks' || randomFiles.has(file)) {
        const start = randomFiles.has(file)
          ? /^var\s+(serifu_list|kouka_list)\s*=\s*\[$/.exec(s)
          : /^f\.(Item|my_Item|talks|Kaihatu|Sex_Count)\s*=\s*\[$/.exec(s)
        if (start) table = start[1]
        else if (/^\]\s*;?$/.test(s)) table = null
        if (table && pairs) return tableField(raw,pairs,table)
      }
      if (!pairs) return raw
      if (file === 'data/scenario/_Buy_Item.ks') return specialField(raw,pairs,file)
      if (file === 'data/scenario/Oni_Name1.ks') return titleFragment(raw,pairs)
      if (file === 'data/scenario/config.ks') {
        const sample = /^(\s*tf\.text_sample\s*=\s*')([^'\\\r\n]+)('\s*;\s*)$/.exec(raw)
        if (sample) {
          const target = pairs.get(sample[2])
          if (plain(target) && !/["'\\=&%]/.test(target)) return sample[1] + target + sample[3]
        }
      }
      return display(raw,pairs,refs,rules)
    }
    if (s.startsWith('/*')) {
      if (!s.endsWith('*/')) end = /\*\/$/
      return raw
    }
    if (!s || /^[;*]/.test(s)) return raw
    if (s.startsWith('#') && file !== 'data/scenario/Tutorial.ks') return raw
    const block = s.match(/(?:\[|^@)(iscript|html|ignore)\b/i)
    if (block) {
      const kind = block[1].toLowerCase()
      const stop = {iscript:'endscript',html:'endhtml',ignore:'endignore'}[kind]
      const marker = new RegExp('(?:\\[|^@)' + stop + '\\b','i')
      if (!marker.test(s)) { end = marker; script = kind === 'iscript' }
      return raw
    }
    if (!pairs) return raw
    if (file === 'data/scenario/config.ks') {
      const sample = /^(\s*tf\.text_sample\s*=\s*')([^'\\\r\n]+)('\s*;\s*)$/.exec(raw)
      if (sample) {
        const target = pairs.get(sample[2])
        if (plain(target) && !/["'\\=&%]/.test(target)) return sample[1] + target + sample[3]
      }
    }
    if (s.startsWith('[eval ')) return rules ? assignment(raw,pairs,rules) : specialField(raw,pairs,file)
    if (s.startsWith('[tb_autosave ')) return specialField(raw,pairs,file)
    if (s.startsWith('@')) return raw.slice(0,raw.indexOf('@')) + label(raw.trimStart(),pairs)
    const segments = parts(raw)
    if (!segments) return raw
    return segments.map(part=>{
      if (part.startsWith('[')) return label(part,pairs)
      const source = part.trim()
      const target = source && pairs.get(source)
      return target ? part.replace(source, () => target) : part
    }).join('')
  })
}
module.exports = {load, compile, apply}
