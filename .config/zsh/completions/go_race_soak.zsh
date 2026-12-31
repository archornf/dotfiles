# go_race_soak.py of {my_notes_path}/scripts/wow/server_console: runs a Go server port with Go's race
# detector and lists the data races. The options come from the script's argparse.
#
#   python3 go_race_soak.py <Tab>                          the Go ports with a world server
#   python3 go_race_soak.py mangos-tbc-go --minutes <Tab>
#   python3 go_race_soak.py mangos-tbc-go --memory <Tab>   the limit, only used on Linux

_go_race_soak_ports() {
    local -a ports=($code_root_dir/dev/go/*/cmd/mangosd(N/:h:h:t))
    _describe -t ports 'Go port' ports
}

_go_race_soak() {
    _py_argparse 'port=_go_race_soak_ports' '--minutes=(0 5 15)' '--memory=(7G 8G 9G)' '--tags=(enable_playerbots)'
}

custom_completion_script _go_race_soak server_console/go_race_soak.py
