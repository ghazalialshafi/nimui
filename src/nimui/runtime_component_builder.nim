## Instantiates, lays out, binds, and styles live component hierarchies from declarative XML.
##
## Attribute application order (like HaxeUI's ComponentBuilder): geometry -> behaviour-backed
## properties (text, value, selected, pos, min, max, ...) -> widget specific properties ->
## CSS style properties (camelCase attribute -> kebab-case directive) -> inline `style`.

import ./util/log
import std/[options, tables, strutils]
import ./core/component
import ./containers/tree_view_node
import ./core/xml_hook
import ./containers/windows/window
import ./core/item_renderer
import ./component_class_map
import ./containers/box
import ./containers/hbox
import ./containers/grid
import ./containers/scroll_view
import ./locale/locale_manager
import ./containers/side_bar
import ./constants/selection_mode
import ./constants/scroll_mode
import ./constants/scroll_policy
import ./constants/mouse_button
import ./containers/list_view
import ./containers/properties/property
import ./components/pickers/item_picker
import ./components/popups/color_picker_popup
import ./containers/form
import ./containers/list_view
import ./containers/button_bar
import ./containers/accordion
import ./containers/tab_view
import ./components/stepper
import ./components/number_stepper
import ./components/slider
import ./components/range
import ./components/scroll
import ./components/button
import ./components/text_field
import ./components/tab_bar
import ./components/column
import ./containers/header
import ./layouts/layout_factory
import ./parsers/ui/ui_ast
import ./parsers/ui/component_parser
import ./parsers/ui/resolvers/resource_resolver
import ./data/data_source
import ./data/array_data_source
import ./styles/parser
import ./styles/style
import ./styles/style_applier
import ./util/simple_expression_evaluator
import ./util/variant
import ./util/string_util
import ./toolkit
import ./containers/dialogs/dialog
import ./dragdrop/drag_manager
import ./components/text_area
import ./components/image
import ./validators/validators
import ./validators/validator_manager
import ./validators/i_validator
import ./core/interactive_component
import ./styles/composite_style_sheet

var
  scriptBeginHook*: proc() {.closure.} = nil                                   ## fromString starts a view
  scriptEndHook*: proc(root: Component) {.closure.} = nil                      ## ... and has finished building `root`
  scriptHandlerHook*: proc(c: Component, event, code: string) {.closure.} = nil  ## onclick="..." style attributes
  scriptBlockHook*: proc(code: string) {.closure.} = nil                       ## <script> blocks
  scriptBindingHook*: proc(c: Component, prop, expr: string) {.closure.} = nil ## attr="${expr}"

var customTagConstructors: Table[string, proc(): Component {.closure.}]
var customPropertySetters: Table[string, proc(c: Component, v: string) {.closure.}]

proc registerComponentProperty*(tag, name: string, setter: proc(c: Component, v: string) {.closure.}) =
  ## XML attribute `name` of application-defined component `tag` (HaxeUI: a @:clonable public var)
  customPropertySetters[tag.toLowerAscii().replace("-", "") & "." & name.toLowerAscii()] = setter

proc registerComponentTag*(name: string, ctor: proc(): Component {.closure.}) =
  ## application-defined components usable as XML tags (HaxeUI: @:xml / registered classes)
  customTagConstructors[name.toLowerAscii().replace("-", "")] = ctor

proc createComponentByName(name: string): Component =
  let key = name.toLowerAscii().replace("-", "")
  if key == "itemrenderer": return Component(newItemRenderer())
  if customTagConstructors.hasKey(key):
    result = customTagConstructors[key]()
    if not result.isNil: result.addClass(key, false)   # lets registerComponentProperty find the tag again
    return
  if xmlTagConstructors.hasKey(key): return xmlTagConstructors[key]()
  # short forms: hslider -> horizontalslider, vprogress -> verticalprogress, ...
  if key.len > 1 and key[0] == 'h' and xmlTagConstructors.hasKey("horizontal" & key[1 .. ^1]):
    return xmlTagConstructors["horizontal" & key[1 .. ^1]]()
  if key.len > 1 and key[0] == 'v' and xmlTagConstructors.hasKey("vertical" & key[1 .. ^1]):
    return xmlTagConstructors["vertical" & key[1 .. ^1]]()
  logWarn "WARNING: unknown component '" & name & "', creating a plain component"
  newComponent()

proc parseVariant(name, s: string): Variant =
  if name in ["text", "tooltip", "label", "placeholder", "icon", "resource", "id", "group",
              "componentGroup", "selectedId", "title", "shortcut", "value"] and not
     (name == "value" and s.len > 0 and (s[0] in {'0'..'9', '-', '.'})):
    return toVariant(s)
  case s.toLowerAscii()
  of "true": return toVariant(true)
  of "false": return toVariant(false)
  else: discard
  try: return toVariant(parseInt(s))
  except ValueError: discard
  try: return toVariant(parseFloat(s))
  except ValueError: discard
  toVariant(s)

proc applyStyleString(c: Component, css: string) =
  if css.strip().len == 0: return
  let st = newStyle()
  for d in parseDirectives(scaleCssPx(css)): st.applyDirective(d)
  if c.customStyleRaw.isNil: c.customStyle = newStyle()
  c.customStyle.apply(st)
  c.invalidateComponentStyle()

proc stripHtml(s: string): string =
  ## htmlText on a backend without rich text: keep the text, turn <br> into newlines, drop other tags
  var inTag = false
  var tag = ""
  for ch in s:
    if ch == '<': inTag = true; tag = ""
    elif ch == '>' and inTag:
      inTag = false
      if tag.toLowerAscii().strip(chars = {'/', ' '}) == "br": result.add '\n'
    elif inTag: tag.add ch
    else: result.add ch

proc setStyleString*(c: Component, css: string) =
  ## HaxeUI `component.styleString = "filter: blur(2px)"`: replaces the component's custom style
  c.customStyle = nil
  applyStyleString(c, css)

proc setSpecific(c: Component, name, v: string): bool =
  let customKey = c.nodeName.toLowerAscii().replace("-", "") & "." & name.toLowerAscii()
  if customPropertySetters.hasKey(customKey):
    customPropertySetters[customKey](c, v)
    return true
  for cls in c.classes:
    let k = cls.toLowerAscii().replace("-", "") & "." & name.toLowerAscii()
    if customPropertySetters.hasKey(k):
      customPropertySetters[k](c, v)
      return true
  ## widget specific (non behaviour) properties
  result = true
  if c of Property and name in ["type", "min", "max", "step", "forceStep", "precision"]:
    let pr = Property(c)
    try:
      case name
      of "type": pr.typeVal = v
      of "min": pr.minVal = some(parseFloat(v))
      of "max": pr.maxVal = some(parseFloat(v))
      of "step": pr.stepVal = some(parseFloat(v))
      of "forceStep": pr.forceStepVal = some(parseBool(v))
      of "precision": pr.precisionVal = some(parseInt(v))
      else: discard
    except ValueError: return false
    return true
  try:
    case name
    of "reorderable":
      if c of Header: Header(c).columnsReorderable = parseBool(v)
      elif c of Column: Column(c).reorderable = parseBool(v)
      else: return false
    of "minWidth", "minwidth":
      if c of Column: Column(c).minWidth = parseFloat(v)
      else: return false
    of "columns":
      if c of Grid: Grid(c).columns = parseInt(v)
      elif c of Form: Form(c).columns = parseInt(v)
      else: return false
    of "liveTracking", "livetracking":
      if c of ColorPickerPopup: ColorPickerPopup(c).liveTracking = parseBool(v)
      else: return false
    of "contentWidth", "contentwidth":
      if c of ScrollView:
        if v.endsWith("%"): ScrollView(c).percentContentWidth = parseFloat(v[0 .. ^2]) else: ScrollView(c).contentWidth = parseFloat(v)
      else: return false
    of "contentHeight", "contentheight":
      if c of ScrollView:
        if v.endsWith("%"): ScrollView(c).percentContentHeight = parseFloat(v[0 .. ^2]) else: ScrollView(c).contentHeight = parseFloat(v)
      else: return false
    of "position":
      if c of SideBar: SideBar(c).position = v else: return false
    of "method":
      if c of SideBar: SideBar(c).`method=`(v) else: return false
    of "modal":
      if c of SideBar: SideBar(c).modal = parseBool(v)
      elif c of DialogBase: DialogBase(c).modal = parseBool(v)
      else: return false
    of "start":
      if c of Slider: Slider(c).start = parseFloat(v) else: return false
    of "center":
      if c of Slider: Slider(c).center = parseFloat(v) else: return false
    of "minorTicks", "minorticks":
      if c of Slider: Slider(c).minorTicks = parseFloat(v) else: return false
    of "majorTicks", "majorticks":
      if c of Slider: Slider(c).majorTicks = parseFloat(v) else: return false
    of "scrollMode", "scrollmode":
      if c of ScrollView: ScrollView(c).scrollMode = parseScrollMode(v) else: return false
    of "scrollPolicy", "scrollpolicy":
      if c of ScrollView: ScrollView(c).scrollPolicy = parseScrollPolicy(v) else: return false
    of "horizontalScrollPolicy", "horizontalscrollpolicy":
      if c of ScrollView: ScrollView(c).horizontalScrollPolicy = parseScrollPolicy(v) else: return false
    of "verticalScrollPolicy", "verticalscrollpolicy":
      if c of ScrollView: ScrollView(c).verticalScrollPolicy = parseScrollPolicy(v) else: return false
    of "scrollMouseButton", "scrollmousebutton":
      if c of ScrollView: ScrollView(c).scrollMouseButton = parseMouseButton(v) else: return false
    of "emptyContentsText", "emptycontentstext":
      if c of ScrollView: ScrollView(c).emptyContentsText = v else: return false
    of "autoHideScrolls", "autohidescrolls":
      if c of ScrollView: ScrollView(c).autoHideScrolls = parseBool(v) else: return false
    of "allowAutoScroll", "allowautoscroll":
      if c of ScrollView: ScrollView(c).allowAutoScroll = parseBool(v) else: return false
    of "hscrollThumbSize", "hscrollthumbsize":
      if c of ScrollView: ScrollView(c).hscrollThumbSize = parseFloat(v) else: return false
    of "vscrollThumbSize", "vscrollthumbsize":
      if c of ScrollView: ScrollView(c).vscrollThumbSize = parseFloat(v) else: return false
    of "selectionMode", "selectionmode":
      if c of ListView: ListView(c).selectionMode = parseSelectionMode(v)
      else: return false
    of "longPressSelectionTime", "longpressselectiontime":
      if c of ListView: ListView(c).longPressSelectionTime = parseInt(v)
      else: return false
    of "rows":
      if c of HGrid: HGrid(c).rows = parseInt(v)
      else: return false
    of "step":
      if c of Stepper: Stepper(c).step = parseFloat(v)
      elif c of NumberStepper: NumberStepper(c).step = parseFloat(v)
      elif c of Slider: Slider(c).stepVal = some(parseFloat(v))
      else: return false
    of "allowFocus", "allowfocus":
      if c of InteractiveComponent: InteractiveComponent(c).allowFocus = parseBool(v)
      else: return false
    of "pos":
      if c of Slider: Slider(c).pos = parseFloat(v)
      elif c of Range: Range(c).end = parseFloat(v)
      elif c of Stepper: Stepper(c).pos = parseFloat(v)
      elif c of NumberStepper: NumberStepper(c).pos = parseFloat(v)
      else: return false
    of "min":
      if c of Slider: Slider(c).min = parseFloat(v)
      elif c of Range: Range(c).min = parseFloat(v)
      elif c of Scroll: Scroll(c).min = parseFloat(v)
      elif c of Stepper: Stepper(c).min = parseFloat(v)
      elif c of NumberStepper: NumberStepper(c).min = parseFloat(v)
      else: return false
    of "max":
      if c of Slider: Slider(c).max = parseFloat(v)
      elif c of Range: Range(c).max = parseFloat(v)
      elif c of Scroll: Scroll(c).max = parseFloat(v)
      elif c of Stepper: Stepper(c).max = parseFloat(v)
      elif c of NumberStepper: NumberStepper(c).max = parseFloat(v)
      else: return false
    of "pageSize", "pagesize":
      if c of Scroll: Scroll(c).pageSize = parseFloat(v)
      else: return false
    of "selectedIndex":
      if c of ListView: ListView(c).selectedIndices = @[parseInt(v)]
      else: return false
    of "virtual":
      if c of ListView: ListView(c).virtual = parseBool(v)
      else: return false
    of "title":
      if c of Window: Window(c).title = v
      elif c of Dialog: Dialog(c).title = v
      else: return false
    of "resizable":
      if c of Window: Window(c).resizable = parseBool(v)
      elif c of Header: Header(c).columnsResizable = parseBool(v)       # <header resizable="true">
      elif c of Column: Column(c).resizable = parseBool(v)              # <column resizable="true">
      else: return false
    of "minimizable", "maximizable", "collapsable":
      if c of Window: c.behaviours.set(name, toVariant(parseBool(v)))
      else: return false
    of "toggle":
      if c of ButtonBar: ButtonBar(c).toggle = parseBool(v)
      elif c of Button: Button(c).toggle = parseBool(v)
      else: return false
    of "componentGroup", "componentgroup":
      if c of Button: Button(c).componentGroup = v else: return false
    of "repeatInterval", "repeatinterval":
      if c of Button: Button(c).repeatInterval = parseInt(v) else: return false
    of "easeInRepeater", "easeinrepeater":
      if c of Button: Button(c).easeInRepeater = parseBool(v) else: return false
    of "remainPressed", "remainpressed":
      if c of Button: Button(c).remainPressed = parseBool(v) else: return false
    of "repeater":
      if c of Button: Button(c).repeater = parseBool(v)
      else: return false
    of "allowUnselection", "allowunselection":
      if c of ButtonBar: ButtonBar(c).allowUnselection = parseBool(v)
      else: return false
    of "closable":
      if c of TabBar: TabBar(c).closable = parseBool(v)
      elif c of Window: c.behaviours.set("closable", toVariant(parseBool(v)))
      elif c of DialogBase: DialogBase(c).closable = parseBool(v)
      else: return false
    of "sortable":
      if c of Column: Column(c).sortable = parseBool(v)
      else: return false
    of "placeholder":
      if c of TextField: TextField(c).placeholder = v
      else: return false
    of "continuous":
      if c of HBox: HBox(c).continuous = parseBool(v)
      else: return false
    of "readOnly", "readonly":
      if c.behaviours.isRegistered("readOnly"): c.behaviours.set("readOnly", toVariant(parseBool(v)))
      else: return false
    of "userData", "userdata":
      c.userData = toVariant(v)
    of "group":
      # Haxe: `group` is the componentGroup of buttons / option boxes
      if c of Button: Button(c).componentGroup = v
      elif c.behaviours.isRegistered("componentGroup"): c.behaviours.set("componentGroup", toVariant(v))
      else: return false
    of "precision":
      if c of Slider: Slider(c).precision = some(parseInt(v))
      else: return false
    of "selectable":
      discard                                 # text selection is not implemented by the kha-style text display
    of "htmlText", "htmltext":
      c.behaviours.set("text", toVariant(stripHtml(v)))
    of "imageScale", "imagescale":
      if c of Image: Image(c).imageScale = parseFloat(v)
      else: return false
    of "panelWidth", "panelwidth":
      if c of ItemPicker: ItemPicker(c).panelWidth = some(parseFloat(v))
      else: return false
    of "autoScrollToBottom", "autoscrolltobottom":
      if c of TextArea: TextArea(c).autoScrollToBottom = parseBool(v)
      else: return false
    of "draggable":
      if parseBool(v): discard drag_manager.instance().registerDraggable(c)
    else: return false
  except ValueError:
    return false

proc applyProperty*(c: Component, name, value: string) =
  if name.startsWith("xmlns"): return          # namespace declarations carry no property
  if name != "id" and value.startsWith("${") and value.endsWith("}") and not scriptBindingHook.isNil:
    scriptBindingHook(c, name, value[2 ..< value.len - 1])
    return
  if name != "id" and "{{" in value and "}}" in value:
    # Haxe: `{{key, param}}` in an attribute -> LocaleManager binding (re-evaluated on language change)
    locale_manager.instance().registerComponent(c, name, nil, value)
    return
  case name
  of "id", "text", "width", "height", "styleNames", "styleName", "style", "layout", "layoutName",
     "condition", "left", "top", "percentWidth", "percentHeight":
    discard                                  # handled structurally by the parser/builder
  of "hidden":
    if parseBool(value): c.hide()
  of "includeInLayout", "includeinlayout":
    c.includeInLayout = parseBool(value)
  else:
    if name.startsWith("on") and name.len > 2 and name[2].isUpperAscii or name in ["onclick", "onchange"]:
      if not scriptHandlerHook.isNil: scriptHandlerHook(c, name[2 .. ^1].toLowerAscii(), value)
      return
    if name in ["pos", "min", "max", "pageSize", "pagesize", "step"] and c.setSpecific(name, value):
      discard
    elif c.behaviours.isRegistered(name):
      c.behaviours.set(name, parseVariant(name, value))
    elif c.setSpecific(name, value):
      discard
    else:
      let kebab = toDashes(name)
      let st = newStyle()
      for d in parseDirectives(scaleCssPx(kebab & ": " & value & ";")): st.applyDirective(d)
      if st.customDirectives.len == 0:
        if c.customStyleRaw.isNil: c.customStyle = newStyle()
        c.customStyle.apply(st)
        c.invalidateComponentStyle()
      else:
        logWarn "WARNING: unknown property '" & name & "' on <" & c.nodeName & ">"

proc buildDataSource(items: seq[Table[string, string]]): DataSource[Variant] =
  let ds = newArrayDataSource[Variant]()
  for rec in items:
    if rec.hasKey("text") and (rec.len == 1 or (rec.len == 2 and rec.getOrDefault("id") == "item")):
      discard ds.add(toVariant(rec["text"]))
    else:
      var obj = newObjectVariant()
      for k, v in rec: obj.setField(k, parseVariant(k, v))
      discard ds.add(obj)
  DataSource[Variant](ds)

proc buildComponentFromInfo*(info: ComponentInfo): Component

proc makeTreeRendererFn(tmpl: ComponentInfo): proc(): ItemRenderer {.closure.} =
  result = proc(): ItemRenderer =
    let r = buildComponentFromInfo(tmpl)
    if r of ItemRenderer: ItemRenderer(r) else: newItemRenderer()

proc makeTemplateFn(tmpl: ComponentInfo): proc(): ItemRenderer {.closure.} =
  ## NB: a closure created inside the child loop captured one shared `tmpl`, so every <item-renderer>
  ## template of a table built the *last* one; taking it as a parameter gives each closure its own copy.
  result = proc(): ItemRenderer =
    let r = buildComponentFromInfo(tmpl)
    if r of ItemRenderer: ItemRenderer(r) else: newItemRenderer()

proc buildComponentFromInfo*(info: ComponentInfo): Component =
  if info.isNil: return nil
  if info.condition.len > 0 and not evalCondition(info.condition):
    return nil

  result = nil
  if info.direction.len > 0:
    # Haxe ComponentMacros: directional components (scroll, slider, progress, rule, splitter, ...) are created from "<direction><type>"
    let dirKey = info.direction.toLowerAscii() & info.type.toLowerAscii().replace("-", "")
    if customTagConstructors.hasKey(dirKey) or xmlTagConstructors.hasKey(dirKey):
      result = createComponentByName(dirKey)
  if result.isNil: result = createComponentByName(info.type)
  if info.id.len > 0: result.id = info.id
  if not scriptBlockHook.isNil:
    for code in info.scriptlets: scriptBlockHook(code)

  if info.left.isSome: result.left = px(info.left.get())          # pixel sizes follow the UI scale (1.0 unless HiDPI)
  if info.top.isSome: result.top = px(info.top.get())
  if info.width.isSome: result.width = px(info.width.get())
  if info.height.isSome: result.height = px(info.height.get())
  if info.percentWidth.isSome: result.percentWidth = info.percentWidth.get()
  if info.percentHeight.isSome: result.percentHeight = info.percentHeight.get()
  if info.text.len > 0:
    if info.text.startsWith("${") and info.text.endsWith("}") and not scriptBindingHook.isNil:
      scriptBindingHook(result, "text", info.text[2 ..< info.text.len - 1])
    elif "{{" in info.text and "}}" in info.text:
      locale_manager.instance().registerComponent(result, "text", nil, info.text)
    else:
      result.behaviours.set("text", toVariant(info.text))
  if info.styleNames.len > 0:
    for sn in info.styleNames.splitWhitespace(): result.addClass(sn)
  if info.layoutName.len > 0:
    result.layout = createFromName(info.layoutName)

  for k, v in info.properties: result.applyProperty(k, v)
  if info.style.len > 0: result.applyStyleString(info.style)

  if info.validators.len > 0 and result of InteractiveComponent:
    let list = newValidators()
    for vi in info.validators:
      let inst = validator_manager.instance().createValidator(vi.`type`)
      if inst.isNil:
        logWarn "WARNING: unknown validator '" & vi.`type` & "'"
        continue
      for k, v in vi.properties: inst.setProperty(k, parseVariant(k, v))
      list.list.add inst
    if list.len > 0: InteractiveComponent(result).validators = list

  if info.dataItems.len > 0 or info.data.len > 0:
    let ds = buildDataSource(info.dataItems)
    if result of ItemPicker: ItemPicker(result).dataSource = ds
    else: result.dataSource = ds

  for childInfo in info.children:
    let ck = childInfo.type.replace("-", "").toLowerAscii()
    if ck == "itemrenderer" and result of TreeViewBase:
      # (a TreeView is also a ScrollView: this must come first) templates are built through a helper so each owns its closure
      let fn = makeTreeRendererFn(childInfo)
      if childInfo.id == "expandable": TreeViewBase(result).expandableRendererFn = fn
      else: TreeViewBase(result).itemRendererFn = fn
      continue
    if ck == "itemrenderer" and (result of Box or result of ScrollView):
      let fn = makeTemplateFn(childInfo)       # a helper, so every template owns its closure environment
      if result of Box: Box(result).rendererFactoryFn = fn
      setRendererTemplate(result, fn)
      if result of ScrollView: addCellTemplate(result, fn)
      continue
    let child = buildComponentFromInfo(childInfo)
    if not child.isNil:
      discard result.addComponent(child)

proc fromString*(xmlData: string, resolver: ResourceResolver = nil): Component =
  let parser = newComponentParser()
  let info = parser.parse(xmlData, resolver)
  if info.isNil: return nil

  for s in info.styles:
    if s.scope == "global":
      toolkit.styleSheet().parse(s.style)

  if not scriptBeginHook.isNil: scriptBeginHook()
  result = buildComponentFromInfo(info)
  if not scriptEndHook.isNil: scriptEndHook(result)

buildComponentFromXml = proc(xml: string): Component = fromString(xml)
