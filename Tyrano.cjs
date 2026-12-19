const {app, BrowserWindow, protocol, net} = require('electron')
const overlay = require('./Overlay.cjs')
const locale = require('./Localization.cjs')
const path = require('node:path')
const root = process.argv[2]
if (!root || !path.isAbsolute(root)) throw Error('Missing game root')
const {pathToFileURL} = require('node:url')
const fs = require('node:fs/promises')
protocol.registerSchemesAsPrivileged([{scheme:'island', privileges:{standard:true,secure:true,supportFetchAPI:true,stream:true}}])
const mv = process.argv[3] === "--rpg-mv"
const mz = process.argv[3] === "--rpg-mz"
let game
app.whenReady().then(async () => {
  let pack
  if (!mv && !mz && process.argv.includes('--islands-zh')) {
    try {
      pack = await locale.load(path.join(app.getPath('userData'), 'Translations', 'zh-CN.json'))
    } catch (error) {
      require('electron').dialog.showErrorBox('语言包无效，本次使用原文', error.message.slice(0,180))
    }
  }
  protocol.handle('island',async request=>{
    const url = new URL(request.url)
    const file = path.resolve(root, '.'+decodeURIComponent(url.pathname))
    if (url.host !== 'game' || !file.startsWith(root+path.sep)) return new Response(null,{status:403})
    if (!root.endsWith(".asar")) {
      const resolved = await fs.realpath(file).catch(()=>null)
      if (resolved !== file) return new Response(null,{status:404})
    }
    const relative = path.relative(root, file)
    if (pack && overlay.accepts(relative)) {
      const png = await overlay.read(app.getPath('userData'),relative,file)
      if (png) return new Response(png,{headers:{'Content-Type':'image/png','Cache-Control':'no-store','X-Islands-Overlay':'1'}})
    }
    const lines = pack?.files.get(relative)
    if (lines) {
      try {
        const source = await fs.readFile(file, 'utf8')
        return new Response(locale.apply(source, lines, relative), {headers:{'Content-Type':'text/plain; charset=utf-8','Cache-Control':'no-store'}})
      } catch (error) {
        console.warn('语言包未应用', error.message)
      }
    }
    if (!mv && !mz && file === path.join(root,'data/system/Config.tjs')) {
      const config = await fs.readFile(file,'utf8')
      return new Response(config.replace(/(;\s*configSave\s*=\s*)file\b/g,'$1webstorage'),{headers:{'Content-Type':'text/plain; charset=utf-8'}})
    }
    return net.fetch(pathToFileURL(file).href,{headers:request.headers})
  })
  game = new BrowserWindow({
    width:mv ? 1088 : 1280, height:mv ? 832 : 720, useContentSize:true, backgroundColor:'#10101c',
    webPreferences:{sandbox:true, contextIsolation:true, nodeIntegration:false}
  })
  game.webContents.setWindowOpenHandler(() => ({action:'deny'}))
  game.webContents.on('will-navigate',event => event.preventDefault())
  if (pack && pack.font !== 'original') {
    game.webContents.on('did-finish-load', () => {
      game.webContents.insertCSS(`.message_inner, .message_inner *, .glink_button, .text_box, .chara_name_area { font-family: "${pack.font}", sans-serif !important; }`).catch(console.error)
    })
  }
  if (pack && pack.ui) {
    game.webContents.on('did-finish-load', () => {
      const word = JSON.stringify(pack.ui.word || {})
      const ids = JSON.stringify(pack.ui.ids || {})
      game.webContents.executeJavaScript(`
        (() => {
          if (window.tyrano_lang && window.tyrano_lang.word) Object.assign(window.tyrano_lang.word, ${word})
          for (const [id, text] of Object.entries(${ids})) {
            const element = document.getElementById(id)
            if (element) element.textContent = text
          }
        })()
      `).catch(console.error)
    })
  }
  // RPG Maker only enables fit-to-window by default on NW.js and mobile.
  if (mv || mz) game.webContents.on('did-finish-load', () => {
    game.webContents.executeJavaScript(`
      if (window.Graphics && Graphics._stretchEnabled === false) {
        Graphics._switchStretchMode()
      }
    `).catch(console.error)
  })
  await game.loadURL("island://game/index.html")
})
app.on('window-all-closed',()=>app.quit())
