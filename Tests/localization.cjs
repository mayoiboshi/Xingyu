const assert = require('node:assert/strict')
const {compile,apply} = require('../Localization.cjs')
const file = 'data/scenario/demo.ks'
const entry = {file,line:1,source:'Sample',target:'示例'}
const pack = {version:1,font:'original',entries:[entry]}
const run = (s,line=1) => apply(s,compile({...pack,entries:[{...entry,line}]}).files.get(file))
assert.equal(run('  Sample[p]\r\nSample'), '  示例[p]\r\nSample')
assert.equal(run('Changed[p]'),'Changed[p]')
assert.equal(run('[glink text="Sample" target="Sample"]'),'[glink text="示例" target="Sample"]')
assert.equal(run("  @ptext text='Sample'"),"  @ptext text='示例'")
for(const s of ['[iscript]\nSample\n[endscript]','@html\nSample\n@endhtml','/*\nSample\n*/']) assert.equal(run(s,2),s)
assert.equal(run('[iscript]\nSample\n[endscript]\nSample',4),'[iscript]\nSample\n[endscript]\n示例')
for (const target of ['[jump]','<html>','@eval','x\ny']) assert.throws(()=>compile({...pack,entries:[{...entry,target}]}))
assert.throws(()=>compile({...pack,entries:[entry,entry]}))
for (const tag of ['glink','notice','tb_ptext_show','mtext']) {
  const s = `[${tag} cond="f.a[34] >= 1 && f.b <= 2" text="Sample" target="*Sample"]`
  assert.equal(run(s),s.replace('text="Sample"','text="示例"'))
}
assert.equal(run('[button hint="Sample" name="Sample"]'),'[button hint="示例" name="Sample"]')
for (const s of ['[eval exp="text=\'Sample\'"]','[glink text="Sample" cond="bad]','[glink text="&f.Sample"]','[glink cond=" text=\'Sample\'"]']) assert.equal(run(s),s)
const dyn = "[iscript]\nf.名称表示 = 'Sample　（' + f.my_Item[0].my_kazu + '）';\n[endscript]\n[glink text=\"&f.名称表示\"]"
assert.equal(run(dyn,2),dyn.replace('Sample','示例'))
const unused = dyn.split('\n').slice(0,3).join('\n')
assert.equal(run(unused,2),unused)
assert.equal(apply(dyn,new Map([[2,new Map([['Sample',"a';b()"]])]])),dyn)
const names='data/scenario/Oni_Name1.ks'
const script='[iscript]\r\n  f.Oni_Name3 = "Sample";\r\n[endscript]'
const values=new Map([[2,new Map([['Sample','TEST']])]])
assert.equal(apply(script,values,names),script.replace('Sample','TEST'))
assert.equal(apply(script,values,file),script)
for(const prefix of ['// f.Oni_Name3','f.Oni_Name4','f.other']){
  const s=script.replace('f.Oni_Name3',prefix)
  assert.equal(apply(s,values,names),s)
}
const day='data/scenario/__Main_friday.ks'
const meal='[eval exp="f.Gohan = \'Sample\' "]'
const change=(s,file,target='TEST')=>apply(s,new Map([[1,new Map([['Sample',target],['週','UNIT']])]]),file)
assert.equal(change(meal,day),meal.replace('Sample','TEST'))
for(const s of [meal.replace('Gohan','other'),meal.replace(' = ',' == '),meal.replace(' "]',' + f.other "]'),';'+meal])
  assert.equal(change(s,day),s)
assert.equal(change(meal,file),meal)
for(const value of ["a';f.x='x",'\\','&x','[jump]','']) assert.equal(change(meal,day,value),meal)
const weeks='[eval exp="f.ライブカウント = \'Sample\' + f.i + \'週\'"]'
assert.equal(change(weeks,'data/scenario/Tre_Select.ks'),weeks.replace('Sample','TEST').replace('週','UNIT'))
const percent='[eval exp="f.えっち = \'Sample　　100％\'"]'
assert.equal(change(percent,'data/scenario/__Main_Furo.ks'),percent.replace('Sample','TEST'))
const table='data/scenario/_Array_.ks'
const scoped=(id,body)=>'[iscript]\r\nf.'+id+' = [\r\n'+body+'\r\n];\r\n[endscript]'
const third=(s,file,target='TEST')=>apply(s,new Map([[3,new Map([['Sample',target]])]]),file)
const row=scoped('talks',"{id: 1, title:'Sample',text:'Sample', read:false},")
assert.equal(third(row,table),row.replace('Sample','TEST'))
for(const value of ["a';f.x=1",'$'+'{x}','[jump]',''])assert.equal(third(row,table,value),row)
const ignored=scoped('Live_Card','"name": "Sample",')
assert.equal(third(ignored,table),ignored)
const random=scoped('kouka_list','"Sample",').replace('f.kouka_list','var kouka_list')
assert.equal(third(random,'data/scenario/__Main_Furo_Shori.ks'),random.replace('Sample','TEST'))
assert.equal(third(random,file),random)
const autosave='[tb_autosave  title="Sample"  ]'
assert.equal(change(autosave,'data/scenario/__Main_Kyuuka.ks'),autosave.replace('Sample','TEST'))
assert.equal(change(autosave,file),autosave)
console.log('Localization PASS')
