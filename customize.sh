#!/sbin/sh
SKIPUNZIP=0

ui_print "****************************************"
ui_print "  HyperOS Log Exporter v1.0"
ui_print "  Author: SagarMahto"
ui_print "****************************************"

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/bin/collect_logs.sh" 0 0 0755
