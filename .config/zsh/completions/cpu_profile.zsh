# cpu_profile.py of {my_notes_path}/scripts/wow/server_console: where a program spends its CPU time, without
# perf. Linux only, so there is no .ps1 twin. The options come from the script's argparse.
#
#   python3 cpu_profile.py <Tab>                              record, report, compare
#   python3 cpu_profile.py report port.prof --thread <Tab>    busiest, all
#   python3 cpu_profile.py record port.prof -- <Tab>          the program to run, then its files

_cpu_profile() {
    # record <file> -- <program> [args]: behind the -- comes another command line
    local dashes=${words[(I)--]}
    if (( dashes > 1 && CURRENT > dashes )) && [[ $words[2] == record ]]; then
        shift $dashes words
        (( CURRENT -= dashes ))
        _normal
        return
    fi
    _py_argparse 'file=_files -g "*.prof"' 'other=_files -g "*.prof"' '--thread=(busiest all)' \
        '--after=(0 20 70 300)' '--seconds=(30 60 120)' '--top=(30 60 100)'
}

custom_completion_script _cpu_profile server_console/cpu_profile.py
