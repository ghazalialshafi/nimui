## Every code snippet of skills/nimui/SKILL.md, compiled (native and js) by tools/docs/check_docs.sh so the skill cannot drift.
import std/options
import nimui
import ../../src/nimui/components/[label, text_field, text_area, check_box, drop_down, slider, text_styling]
import ../../src/nimui/containers/menus/menu
import ../../src/nimui/containers/dialogs/[dialogs, message_box, dialog_button]
import ../../src/nimui/events/[menu_event, item_event]
import ../../src/nimui/data/array_data_source
import ../../src/nimui/util/[timer, syntax_highlight]
import ../../src/nimui/containers/row_header
import ../../src/nimui/styles/composite_style_sheet
import ../../src/nimui/backend/toolkit_init

let app = newAppImpl()
app.options.title = "demo"; app.options.width = 420; app.options.height = 300     # native only
app.init(proc() =
  let root = fromString("""
    <vbox width="100%" height="100%" style="padding:12px; spacing:8px;">
      <textfield id="name" placeholder="name" width="100%"/>
      <checkbox id="ok" text="OK"/>
      <hslider id="vol" min="0" max="10" pos="3"/>
      <dropdown id="size" text="Size"><data><item text="S"/><item text="M"/></data></dropdown>
      <listview id="lv" width="160" height="80"/>
      <button id="go" text="Go" tooltip="hint"/>
      <label id="status"/>
    </vbox>""")
  discard screen.instance().addComponent(root)

  # find + read/write values
  let name = findComponent[TextField](root, "name")
  let ok = findComponent[CheckBox](root, "ok")
  let vol = findComponent[HorizontalSlider](root, "vol")
  let size = findComponent[DropDown](root, "size")
  let status = findComponent[Label](root, "status")
  name.text = "x"; ok.selected = true; vol.pos = 5.0; size.selectedIndex = 1

  # events: handler type follows the event class
  findComponent[Button](root, "go").registerEvent(EventClick, proc(e: MouseEvent) =
    status.text = name.text & " " & $ok.selected & " " & $vol.pos & " " & size.text)
  vol.registerEvent(EventChange, proc(e: UIEvent) = discard e.value.toString())

  # list data from code
  let lv = findComponent[ListView](root, "lv")
  lv.dataSource = fromSeq[Variant](@[toVariant("A"), toVariant("B")])
  lv.registerEvent(EventChange, proc(e: UIEvent) = status.text = lv.selectedItem.toString())
  lv.selectedIndex = 0
  var row = newObjectVariant(); row.setField("name", toVariant("Ann"))     # rows with fields (tables)

  # dialogs
  discard messageBox("Save?", "Confirm", MessageBoxType.Question, true,
    proc(btn: DialogButton) = status.text = string(btn))

  # timers / later
  discard newTimer(1000, proc() = status.text = "tick")
  callLater(proc() = discard)

  # syntax highlighting
  let ta = newTextArea()
  ta.setStyleSpans(highlight("proc x = discard", "nim", lightTheme))

  # styling from code
  root.customStyle.backgroundColor = some(0xFFFFFF)
  name.addClass("big")
  styleSheet().parse(".big { font-size: 20px; }", "mine")
  changeTheme("dark"))
app.start()
