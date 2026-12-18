# CLI entry point for the included DE10-Lite Quartus project.
# quartus_sh -t vending_machine.tcl compile
package require ::quartus::project
package require ::quartus::flow

set project_path [file join [file dirname [file normalize [info script]]] vending_top]
project_open $project_path
if {[lsearch -exact $argv compile] >= 0} {
    execute_flow -compile
}
project_close
