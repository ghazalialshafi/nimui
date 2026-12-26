import std/[strutils, options]
import pixie
import ../src/nimui/sdl3
import ../src/nimui/core/component
import ../src/nimui/core/screen
import ../src/nimui/runtime_component_builder
import ../src/nimui/components/text_field
import ../src/nimui/components/number_stepper
import ../src/nimui/components/text_area
import ../src/nimui/components/button
import ../src/nimui/components/stepper
import ../src/nimui/components/option_stepper
import ../src/nimui/containers/horizontal_splitter
import ../src/nimui/containers/tree_view
import ../src/nimui/containers/collapsible
import ../src/nimui/containers/table_view
import ../src/nimui/components/column
import ../src/nimui/components/vertical_scroll
import ../src/nimui/components/scroll
import ../src/nimui/containers/list_view
import ../src/nimui/util/variant
import ../src/nimui/events/ui_event
import ../src/nimui/data/data_source
import ../src/nimui/events/sort_event
import ../src/nimui/util/variant
import ../src/nimui/backend/app_impl
import ../src/nimui/backend/input_impl
import ../src/nimui/backend/component_impl
import ../src/nimui/events/ui_event
import ../src/nimui/data/data_source
import ../src/nimui/events/sort_event
import ../src/nimui/util/variant

import ../src/nimui/events/item_event
import ../src/nimui/events/column_event
import ../src/nimui/components/column
import ../src/nimui/components/label
import ../src/nimui/containers/header
import ../src/nimui/components/check_box
var keep: seq[string]
proc injectMotion(x, y: float) =
  var e: sdl3.Event
  e.motion.`type` = EVENT_MOUSE_MOTION; e.motion.x = x; e.motion.y = y
  discard pushEvent(e)
proc injectButton(down: bool, x, y: float) =
  var e: sdl3.Event
  e.button.`type` = if down: EVENT_MOUSE_BUTTON_DOWN else: EVENT_MOUSE_BUTTON_UP
  e.button.button = 1; e.button.down = down; e.button.x = x; e.button.y = y
  discard pushEvent(e)
proc injectText(s: string) =
  keep.add s
  var e: sdl3.Event
  e.text.`type` = EVENT_TEXT_INPUT
  e.text.text = keep[^1].cstring
  discard pushEvent(e)
proc injectKey(down: bool, key: uint32, scancode: int, md: uint32 = 0) =
  var e: sdl3.Event
  e.key.`type` = if down: EVENT_KEY_DOWN else: EVENT_KEY_UP
  e.key.down = down
  e.key.key = key
  e.key.scancode = cast[type(e.key.scancode)](scancode)
  e.key.`mod` = cast[type(e.key.`mod`)](md)
  discard pushEvent(e)

let app = newAppImpl()
app.options.width = 520; app.options.height = 300
app.options.title = "nimui column drag"
var root: Component
app.init(proc() =
  root = fromString("""<vbox style="padding:10px;spacing:8px;">
<tableview id="t1" width="440" height="110">
  <header resizable="true" reorderable="true">
    <column id="a" text="A" width="100" sortable="true"/>
    <column id="b" text="B" width="100"/>
    <column id="c" text="C" width="100"/>
  </header>
  <data><item a="a0" b="b0" c="c0"/><item a="a1" b="b1" c="c1"/></data>
</tableview>
<tableview id="t2" width="440" height="110">
  <header>
    <column id="a" text="A" width="100"/>
    <column id="b" text="B" width="100"/>
  </header>
  <data><item a="a0" b="b0"/></data>
</tableview>
<scrollview id="sv" width="460" height="130" contentWidth="100%">
  <vbox>
    <tableview id="t3" width="440" height="100">
      <header resizable="true" reorderable="true">
        <column id="a" text="A" width="100"/>
        <column id="b" text="B" width="100"/>
      </header>
      <data><item a="a0" b="b0"/></data>
    </tableview>
    <box width="10" height="260"/>
  </vbox>
</scrollview>
</vbox>""")
  discard screen.instance().addComponent(root))
proc frames(n: int) =
  for _ in 0 ..< n: app.frame(); delay(8)
proc center(c: Component): (float, float) =
  let (x, y) = c.screenXY()
  (x + c.width() / 2, y + c.height() / 2)
proc clickAt(x, y: float) =
  injectMotion(x, y); frames(2)
  injectButton(true, x, y); frames(2)
  injectButton(false, x, y); frames(3)
proc click(c: Component, dx = 0.0) =
  let (x, y) = c.center()
  clickAt(x + dx, y)
proc typeText(s: string) = injectText(s); frames(3)
proc key(code: uint32, sc: int, md: uint32 = 0) =
  injectKey(true, code, sc, md); frames(2)
  injectKey(false, code, sc, md); frames(2)
const
  ctrl = 0x40'u32
  shift = 0x01'u32
proc backspace() = key(8, 42)
proc left(md: uint32 = 0) = key(0x40000050'u32, 80, md)
proc right(md: uint32 = 0) = key(0x4000004F'u32, 79, md)
proc home() = key(0x4000004A'u32, 74)
proc endk() = key(0x4000004D'u32, 77)
proc del() = key(127, 76)
proc ctrlKey(ch: char) = key(uint32(ch), 0, ctrl)

var failures = 0
proc check(name: string, ok: bool, info = "") =
  echo (if ok: "PASS  " else: "FAIL  "), name, (if info.len > 0: "  (" & info & ")" else: "")
  if not ok: inc failures
frames(8)
let t1 = findComponent[TableView](root, "t1")
let t2 = findComponent[TableView](root, "t2")
proc col(t: TableView, id: string): Column =
  for c in t.columns():
    if c.id == id: return c
  nil
proc rowTexts(t: TableView, row: int): string =
  ## the texts of one row's cells, left to right
  for r in findComponents[CompoundItemRenderer](t, "", 8):
    if r.itemIndex == row:
      for cell in r.childComponents:
        let l = findComponent[Label](cell, "", true)
        result &= (if l.isNil: "?" else: l.text) & ","
proc drag(fromX, toX, y: float, steps = 6) =
  injectMotion(fromX, y); frames(2)
  injectButton(true, fromX, y); frames(2)
  for i in 1 .. steps:
    injectMotion(fromX + (toX - fromX) * float(i) / float(steps), y); frames(1)
  injectButton(false, toX, y); frames(4)
var moved: seq[string]; var resized: seq[string]
t1.registerEvent(EventColumnMoved, proc(e: ColumnEvent) = moved.add e.column & ":" & $e.oldIndex & ">" & $e.index)
t1.registerEvent(EventColumnResized, proc(e: ColumnEvent) = resized.add e.column)
let b = t1.col("b")
check "ids start in XML order", t1.columnIds() == @["a", "b", "c"], $t1.columnIds()
check "rows start in XML order", rowTexts(t1, 0) == "a0,b0,c0,", rowTexts(t1, 0)
# --- resize: drag the right edge of B 40 px to the right
let w0 = b.width()
let ey = b.screenTop() + b.height() / 2
let edge = b.screenLeft() + b.width() - 3
drag(edge, edge + 40, ey)
check "dragging the right edge widens the column", abs(b.width() - (w0 + 40)) <= 2, $w0 & " -> " & $b.width()
check "resize event fired for column b", "b" in resized, $resized
check "no sorting triggered by a resize drag", b.sortDirection.isNone and t1.col("a").sortDirection.isNone
let firstRowB = findComponent[Component](t1, "", true)
frames(3)
# cells follow the new width
var cellW = -1.0
for r in findComponents[CompoundItemRenderer](t1, "", 8):
  if r.itemIndex == 0: cellW = r.childComponents[1].width()
check "row cells follow the column width", abs(cellW - b.width()) <= 2, $cellW & " vs " & $b.width()
# --- minimum width
let edge2 = b.screenLeft() + b.width() - 3
drag(edge2, edge2 - 400, ey, 10)
check "width stops at the column's minimum", abs(b.width() - b.minWidth) <= 1, $b.width()
# --- reorder: drag A to the right over C
resized.setLen(0)
let a = t1.col("a")
let ax = a.screenLeft() + 30
let cx = t1.col("c").screenLeft() + t1.col("c").width() - 10
drag(ax, cx, ey, 12)
check "column order changed (A moved to the end)", t1.columnIds() == @["b", "c", "a"], $t1.columnIds()
check "rows follow the header order", rowTexts(t1, 0) == "b0,c0,a0,", rowTexts(t1, 0)
check "moved events fired", moved.len >= 1 and moved[^1].startsWith("a:"), $moved
check "no sort click after a reorder drag", a.sortDirection.isNone
# --- a plain click on a sortable column still sorts
a.suppressClick = false
let (px, py) = (a.screenLeft() + a.width() / 2, a.screenTop() + a.height() / 2)
injectMotion(px, py); frames(2); injectButton(true, px, py); frames(2); injectButton(false, px, py); frames(4)
check "a plain click still sorts", a.sortDirection.isSome
# --- not enabled: nothing happens
let b2 = t2.col("b")
let w2 = b2.width()
let e2 = b2.screenLeft() + b2.width() - 3
drag(e2, e2 + 40, b2.screenTop() + b2.height() / 2)
check "without resizable the width does not change", abs(b2.width() - w2) <= 0.5, $w2 & " -> " & $b2.width()
let a2x = t2.col("a").screenLeft() + 30
drag(a2x, t2.col("b").screenLeft() + 60, b2.screenTop() + b2.height() / 2)
check "without reorderable the order does not change", t2.columnIds() == @["a", "b"], $t2.columnIds()
# --- from code
t1.setColumnWidth("b", 150)
frames(3)
check "setColumnWidth", abs(t1.columnWidth("b") - 150) <= 1, $t1.columnWidth("b")
t1.setColumnOrder(@["a", "b", "c"])
frames(4)
check "setColumnOrder restores an order", t1.columnIds() == @["a", "b", "c"] and rowTexts(t1, 1) == "a1,b1,c1,", $t1.columnIds() & " " & rowTexts(t1, 1)
t1.moveColumn("c", 0)
frames(4)
check "moveColumn", t1.columnIds() == @["c", "a", "b"] and rowTexts(t1, 0) == "c0,a0,b0,", $t1.columnIds() & " " & rowTexts(t1, 0)
# --- inside a scrolling view (it used to take the drag for drag-scrolling and starve the column drag)
let t3 = findComponent[TableView](root, "t3")
let b3 = t3.col("b")
let w3 = b3.width()
let e3 = b3.screenLeft() + b3.width() - 3
drag(e3, e3 + 40, b3.screenTop() + b3.height() / 2)
check "resize works inside a scrolling view", abs(b3.width() - (w3 + 40)) <= 2, $w3 & " -> " & $b3.width()
let a3 = t3.col("a")
drag(a3.screenLeft() + 20, t3.col("b").screenLeft() + t3.col("b").width() - 10, a3.screenTop() + a3.height() / 2, 10)
check "reorder works inside a scrolling view", t3.columnIds() == @["b", "a"], $t3.columnIds()
echo "failures: ", failures
quit(if failures == 0: 0 else: 1)
