'use strict'
const fs = require('node:fs/promises')
const path = require('node:path')
const {nativeImage} = require('electron')

function accepts(relative) {
  return /^(?:data\/(?:image|fgimage|bgimage)|tyrano\/images\/system)\/.+\.png$/i.test(relative) &&
    relative.split('/').every(x=>x && !x.startsWith('.') && !x.includes('\\') && !x.endsWith('.asar'))
}
function size(bytes) {
  if (bytes.length < 24 || bytes.toString('hex',0,16)!=='89504e470d0a1a0a0000000d49484452') return null
  const width=bytes.readUInt32BE(16), height=bytes.readUInt32BE(20)
  if (!width || !height || width>8192 || height>8192 || width*height>16777216) return null
  return {width,height}
}

async function read(profile,relative,original) {
  if (!accepts(relative)) return null
  try {
    let file=profile, stat
    for (const part of ['Translations','images',...relative.split('/')]) {
      file=path.join(file,part)
      stat=await fs.lstat(file)
      if (stat.isSymbolicLink()) return null
    }
    if (!stat.isFile() || stat.size>16*1024*1024) return null
    const png=await fs.readFile(file)
    const dims=size(png)
    if (!dims) return null
    if ((await fs.stat(original)).size>32*1024*1024) return null
    const src=await fs.readFile(original)
    const base=size(src)
    if (!base || base.width!==dims.width || base.height!==dims.height) return null
    const decoded=nativeImage.createFromBuffer(png)
    if (decoded.isEmpty()) return null
    const {width,height}=decoded.getSize()
    return width===base.width && height===base.height ? png : null
  } catch { return null }
}
module.exports={read,accepts}
