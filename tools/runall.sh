#!/bin/bash
# usage: flock -n /tmp/runall.lock /tmp/runall.sh   -> results in /tmp/results.txt
export PATH=/home/claude/work/nim-2.2.12/bin:$PATH
cd /home/claude/work/nimui
HEADLESS="test_hidpi test_syntax test_spans_render test_text_edit test_textarea_scroll test_optionbox_group test_slider_in_scrollview test_disabled test_blend_rect test_gradient_local test_direction test_explorer_sources test_style_index test_tree_renderers test_css_functions test_svg_size test_tab_find test_label_retext test_data_ids test_hgrid test_form test_css test_spinner test_canvas test_scrollview_remove test_templates test_notification_headless test_locale test_navigation test_vgrid test_varsize test_scrollview_builder test_tableview test_script test_script_runtime"
LIVE="test_widgets_live test_textfield_live test_inputs_live test_containers_live test_dropdown_live test_table_live test_menu_live test_window_live test_dialog_live test_pickers_live test_colorpopup_live test_itempicker_live test_menuitempicker_live test_monthpicker_live test_propertygrid_live test_tooltip_live test_tooltip_dispose test_cell_edit_live test_rowheader_live test_multiwindow_live test_lifecycle_live test_column_drag_live test_selection_live test_notification_live test_scrollview_live test_dirty_live test_switch_live test_accordion_live test_fade_live test_slider_live test_sidebar_live test_treeview_live test_dropdown2_live test_button_live test_numstepper_live"
ALL="$HEADLESS $LIVE"
[ -n "$ONLY" ] && ALL="$ONLY"
: > /tmp/results.txt; : > /tmp/builds.txt
build(){ n=$1; if timeout -s KILL 400 nim c --hints:off --warnings:off --threads:on -o:/tmp/$n tools/$n.nim >/tmp/build_$n.log 2>&1; then echo "$n OK" >> /tmp/builds.txt; else echo "$n BUILDFAIL" >> /tmp/builds.txt; fi; }
export -f build
printf '%s\n' $ALL | xargs -P 2 -I{} bash -c 'build {}'
for n in $ALL; do
  if grep -q "^$n OK" /tmp/builds.txt; then
    case " $HEADLESS " in
      *" $n "*) out=$(LD_LIBRARY_PATH=/home/claude/work/sdl3/sdl3-3.4.16-linux-x64/lib timeout -s KILL 150 /tmp/$n /tmp/$n.png 2>&1 | tail -5); if echo "$out" | grep -qE "failures: 0|roots=0"; then echo "$n PASS" >> /tmp/results.txt; else echo "$n FAIL: $(echo $out | cut -c1-200)" >> /tmp/results.txt; fi;;
      *) out=$(/home/claude/work/runlive.sh /tmp/$n | tail -40); if echo "$out" | grep -q "FAIL"; then echo "$n FAIL: $(echo "$out" | grep FAIL | head -3 | tr '\n' ' ' | cut -c1-250)" >> /tmp/results.txt; elif echo "$out" | grep -q PASS; then echo "$n PASS" >> /tmp/results.txt; else echo "$n UNKNOWN: $(echo $out | tail -c 200)" >> /tmp/results.txt; fi;;
    esac
  else echo "$n BUILDFAIL" >> /tmp/results.txt; fi
done
echo DONE >> /tmp/results.txt
