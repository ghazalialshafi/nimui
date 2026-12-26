## Small JS/DOM helpers shared by the DOM backend (no dependency on the rest of nimui).
when not (defined(js)):
  {.error: "the DOM backend needs the js target (nim js)".}
import std/dom

type
  CanvasCtx* = ref object of RootObj

proc createEl*(tag: cstring): Element {.importjs: "document.createElement(#)".}
proc setCss*(e: Element, css: cstring) {.importjs: "#.style.cssText = #".}
proc setProp*(e: Element, name, value: cstring) {.importjs: "#.style.setProperty(#, #)".}
proc setText*(e: Element, text: cstring) {.importjs: "#.textContent = #".}
proc setAttr*(e: Element, name, value: cstring) {.importjs: "#.setAttribute(#, #)".}
proc insertBeforeNode*(parent, node, refNode: Node) {.importjs: "#.insertBefore(#, #)".}
proc removeSelf*(e: Node) {.importjs: "(function(n){ if (n.parentNode) n.parentNode.removeChild(n); })(#)".}
proc firstChildOf*(e: Node): Node {.importjs: "#.firstChild".}
proc nextSiblingOf*(e: Node): Node {.importjs: "#.nextSibling".}
proc isNullNode*(e: Node): bool {.importjs: "(# == null)".}
proc sameNode*(a, b: Node): bool {.importjs: "(# === #)".}
var domRoot*: Element = nil     ## host container for the whole UI (owned by the browser platform)

proc rootElement*(): Element =
  if domRoot.isNil:
    domRoot = createEl("div")
    domRoot.setAttr("id", "nimui-root")
    domRoot.setCss("position:absolute;left:0;top:0;width:100%;height:100%;overflow:hidden;")
    document.body.appendChild(domRoot)
  domRoot

proc jsNow*(): float =
  {.emit: "`result` = performance.now();".}
proc windowWidth*(): float =
  {.emit: "`result` = window.innerWidth;".}
proc windowHeight*(): float =
  {.emit: "`result` = window.innerHeight;".}
proc devicePixelRatio*(): float =
  {.emit: "`result` = (window.devicePixelRatio || 1);".}

proc newOffscreenCanvas*(w, h: int): Element {.importjs: "(function(w,h){var c=document.createElement('canvas');c.width=w;c.height=h;return c;})(#, #)".}
proc ctx2d*(canvas: Element): CanvasCtx {.importjs: "#.getContext('2d')".}

proc measureWidthJs(font, text: cstring): float {.importjs: "(function(f,t){var m=window.__nimuiWC||(window.__nimuiWC=new Map());var c=(window.__nimuiMeasure||(window.__nimuiMeasure=document.createElement('canvas').getContext('2d')));var k=f+'|'+t;var v=m.get(k);if(v!==undefined)return v;if(window.__nimuiMeasureFont!==f){c.font=f;window.__nimuiMeasureFont=f;}v=c.measureText(t).width;if(m.size>30000)m.clear();m.set(k,v);return v;})(#, #)".}
  ## memoised per (font, text); the memo is cleared when a web font finishes loading (assets_base)
proc fontHeightJs(font: cstring): float {.importjs: "(function(f){var c=(window.__nimuiMeasure||(window.__nimuiMeasure=document.createElement('canvas').getContext('2d')));c.font=f;window.__nimuiMeasureFont=f;var m=c.measureText('Mg');var h=(m.fontBoundingBoxAscent||0)+(m.fontBoundingBoxDescent||0);return h>0?h:Math.ceil(parseFloat(f.match(/([0-9.]+)px/)[1])*1.15);})(#)".}

var widthCache: seq[(string, float)]   # tiny memo; measuring through canvas is cheap but chatty
proc textWidthPx*(font, text: string): float =
  measureWidthJs(cstring(font), cstring(text))
proc fontHeightPx*(font: string): float =
  fontHeightJs(cstring(font))

proc bytesToBlobUrl*(bytes: string, mime: string): string =
  ## Nim `string` is an array of byte values on the js target.
  var res: cstring
  let m = cstring(mime)
  {.emit: """
  var arr = new Uint8Array(`bytes`.length);
  for (var i = 0; i < `bytes`.length; i++) arr[i] = `bytes`[i] & 255;
  `res` = URL.createObjectURL(new Blob([arr], {type: `m`}));
  """.}
  $res

proc loadImageUrl*(url: string, onDone: proc(w, h: int) {.closure.}) =
  ## decode in the browser; reports natural size (0,0 on error)
  let u = cstring(url)
  let cb = onDone
  {.emit: """
  var im = new Image();
  im.onload = function() { `cb`(im.naturalWidth, im.naturalHeight); };
  im.onerror = function() { `cb`(0, 0); };
  im.src = `u`;
  """.}

proc fetchBytes*(url: string, onDone: proc(ok: bool, bytes: string) {.closure.}) =
  let u = cstring(url)
  let cb = onDone
  {.emit: """
  fetch(`u`).then(function(r){ if(!r.ok) throw 0; return r.arrayBuffer(); }).then(function(b){
    var a = new Uint8Array(b); var s = new Array(a.length);
    for (var i=0;i<a.length;i++) s[i]=a[i];
    `cb`(true, s);
  }).catch(function(){ `cb`(false, []); });
  """.}
