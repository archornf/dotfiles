# md-reader ({code_root_dir}/dev/x/utils/md/md-reader), the site that reads the md notes in
# {my_notes_path}: its command line (server/cli.ts), its server (server/main.ts), run.sh (builds, starts
# the server, opens the browser) and its scripts. The options of cli.ts mirror OPTIONS and HELP in
# server/commands.ts, those of run.sh scripts/run.mjs; the python scripts' are read from their argparse
# (_py_argparse). words[1] is the script's full path, so any clone of the project works.
#
#   node server/cli.ts <Tab>                       the commands
#   node server/cli.ts list --sort <Tab>           SORT_KEYS; --group, --state, --lang the same way
#   node server/cli.ts list --tag <Tab>            the tags of {my_notes_path}/md_reader/tags.json, a,b too
#   node server/cli.ts verify --rule <Tab>         the rules of src/lint/rules.ts, a,b too
#   node server/cli.ts info <Tab>                  the notes, dir by dir
#   node server/cli.ts tags <Tab>                  list, find, set, merge
#   node server/cli.ts stats --category <Tab>      the groups of the same tags.json; --period
#   node server/cli.ts related <Tab>               the notes; without one, how all are connected
#   node server/cli.ts read-version <Tab>          the notes; export has only options
#   ./run.sh --<Tab>
#   python scripts/playtest.py --only <Tab>        the groups of checks; bench.py --only its parts, --note the notes
#   python scripts/test_pc_routes.py --<Tab>       --real, --bg, --port, ...
#
# The PowerShell twin has run.ps1, whose options can be written -NoOpen too.

# reply = the words of export const NAME = [...] in the source file $1
_md_reader_words_read() {
    local line list
    reply=()
    for line in "${(@f)$(<$1)}"; do
        [[ $line == "export const $2 = ["* ]] || continue
        list=${${line#*\[}%%\]*}
        reply=(${(s:, :)list//\'/})
        return
    done
}

# reply = the ids of the rules, each with its severity and what it finds
_md_reader_rules_read() {
    local line match mbegin mend
    reply=()
    for line in "${(@f)$(<$1)}"; do
        [[ $line =~ "^  '([a-z0-9-]+)': \\{ severity: '([a-z]+)', about: '(.*)' \\}," ]] && reply+=("$match[1]:$match[2], ${match[3]//:/ -}")
    done
}

# reply = one part of the notes' tags.json, vocabulary or groups: one record per line, "id": {... "label": "..." ...}
_md_reader_tags_read() {
    local line match mbegin mend
    local -i inside=0
    reply=()
    for line in "${(@f)$(<$1)}"; do
        if [[ $line == *"\"$2\": {"* ]]; then
            inside=1
        elif (( inside )) && [[ $line =~ '^ *"([^"]+)": \{.*"label": "([^"]+)"' ]]; then
            reply+=("$match[1]:$match[2]")
        elif (( inside )); then
            return
        fi
    done
}

# reply = the groups of checks: the check_<name> functions of the given files
_md_reader_checks_read() {
    local file line match mbegin mend
    reply=()
    for file in "$@"; do
        for line in "${(@f)$(<$file)}"; do
            [[ $line =~ '^async def check_([a-z_]+)' ]] && reply+=("$match[1]:${file:t}")
        done
    done
}

# _md_reader_words <NAME> <description> [list]: the words of a constant of src/core/list.ts
_md_reader_words() {
    local -a reply expl
    local file=$_md_reader_root/src/core/list.ts
    [[ -r $file ]] || return 1
    custom_completion_cached "md-reader $1 $file" $file -- _md_reader_words_read $file $1
    if [[ $3 == list ]]; then
        _runner_comma_list values $2 $reply
    else
        _wanted -V values expl $2 compadd -a reply
    fi
}

_md_reader_rules() {
    local -a reply
    local file=$_md_reader_root/src/lint/rules.ts
    [[ -r $file ]] || return 1
    custom_completion_cached "md-reader rules $file" $file -- _md_reader_rules_read $file
    _runner_comma_list rules 'rule' $reply
}

# _md_reader_tags [list] [untagged]
_md_reader_tags() {
    local -a reply
    local file=$my_notes_path/md_reader/tags.json
    [[ -n $my_notes_path && -r $file ]] || return 1
    custom_completion_cached "md-reader tags $file" $file -- _md_reader_tags_read $file vocabulary
    [[ $2 == untagged ]] && reply+=('untagged:the notes without tags')
    if [[ $1 == list ]]; then
        _runner_comma_list tags 'tag' $reply
    else
        _describe -t tags 'tag' reply
    fi
}

_md_reader_groups() {
    local -a reply
    local file=$my_notes_path/md_reader/tags.json
    [[ -n $my_notes_path && -r $file ]] || return 1
    custom_completion_cached "md-reader groups $file" $file -- _md_reader_tags_read $file groups
    _describe -t groups 'group' reply
}

_md_reader_langs() {
    _runner_comma_list langs 'language' 'en:in English' 'sv:in Swedish' 'both:in both'
}

_md_reader_notes() {
    [[ -n $my_notes_path ]] || return 1
    _files -W $my_notes_path -g '*.md(-.)'
}

_md_reader_verify_what() {
    local -a rules=('rules:what is checked')
    _describe -t rules 'the rules' rules
    _md_reader_notes
}

_md_reader_tag_verbs() {
    local -a verbs=('list:the vocabulary' 'find:the tag a text means' 'set:the tags of a note, the main category first' 'merge:one tag into another')
    _describe -V -t verbs 'what to do' verbs
}

# tags set <note> <a,b>, tags merge <from> <into>, tags find <text>
_md_reader_tag_args() {
    case "${words[(r)(set|merge|find)]}:$1" in
        set:1) _md_reader_notes ;;
        set:2) _md_reader_tags list ;;
        merge:*) _md_reader_tags ;;
        *) _message 'text' ;;
    esac
}

_md_reader_commands() {
    local -a commands=(
        'list:the shown notes' 'info:everything about one note' 'search:titles, paths, tags and full text'
        'verify:markdown that renders wrong or badly' 'pair:how the two versions of a note differ'
        'stats:the numbers of the statistics page' 'related:the notes next to one, or how all are connected'
        'state:the state files, counts and problems' "tags:the vocabulary, and a note's tags"
        'preview:what waits on this PC and would be saved' 'save:commits what waits on top of upstream and pushes it'
        'export:the notes as a phone takes them along, their number, size and hash' 'read-version:what changed in a note since a version of it'
    )
    _describe -V -t commands 'command' commands
}

_md_reader_cli() {
    local curcontext=$curcontext state line ret=1
    local -A opt_args
    # the subcommands see their own words: the script's path is gone there
    local _md_reader_root=${words[1]:A:h:h}
    local -a common=(
        '(- *)'{-h,--help}'[the help]'
        '--notes=[the notes repo (else $my_notes_path)]:dir:_files -/'
        '--cache=[where md-reader keeps its cache]:dir:_files -/'
        '--phone[only what a phone shows (its own ignore rules count too)]'
        '--json[the result as json]'
    )
    _arguments -C $common '1:command:_md_reader_commands' '*:: :->args' && ret=0
    [[ $state == args ]] || return ret
    case $words[1] in
        list)
            _arguments $common \
                '(-s --sort)'{-s+,--sort=}'[by what]:key: _md_reader_words SORT_KEYS key' \
                '(--desc)--asc[the first or oldest on top]' \
                '(--asc)--desc[the last or newest on top]' \
                '(-g --group)'{-g+,--group=}'[in groups]:key: _md_reader_words GROUP_KEYS key' \
                '(-t --tag)'{-t+,--tag=}'[with these tags (a,b)]:tags: _md_reader_tags list untagged' \
                '--tag-mode=[any or all of the tags, or as the main one]:mode:((any\:"one of them is enough" all\:"every one of them" main\:"as the main category"))' \
                '--state=[the reading state (a,b)]:states: _md_reader_words READ_STATES state list' \
                '--lang=[the language of the text (a,b)]:languages:_md_reader_langs' \
                '--uncommitted[only files with uncommitted changes]' \
                '--hidden[what the ignore rules hide, and by which rule]' \
                '1:folder:_files -W "$my_notes_path" -/' && ret=0
            ;;
        info)
            _arguments $common '--show-cmd[print the git commands instead]' '1:note:_md_reader_notes' && ret=0
            ;;
        search)
            _arguments $common '(-n --limit)'{-n+,--limit=}'[how many at most]:count:(10 20 50)' '*:words:' && ret=0
            ;;
        verify)
            _arguments $common \
                '(-e --errors-only)'{-e,--errors-only}'[no warnings]' \
                '(-r --rule)'{-r+,--rule=}'[only these rules (a,b)]:rules:_md_reader_rules' \
                '--summary[only the counts per rule]' \
                '--external[also asks the web whether the linked addresses still exist]' \
                '1:note or folder:_md_reader_verify_what' && ret=0
            ;;
        pair)
            _arguments $common '1:note:_md_reader_notes' && ret=0
            ;;
        tags)
            _arguments $common \
                '(-w --write)'{-w,--write}'[write it to the checkout (else a dry run)]' \
                '1:what to do:_md_reader_tag_verbs' '2: : _md_reader_tag_args 1' '3: : _md_reader_tag_args 2' && ret=0
            ;;
        save)
            _arguments $common \
                '--ops=[these operations instead, a json list (- for stdin)]:file:_files -g "*.json(-.)"' \
                '--device=[the phone they come from]:name:' \
                '--sync-id=[the same again for a retry]:id:' && ret=0
            ;;
        stats)
            _arguments $common \
                '(-p --period)'{-p+,--period=}'[which time]:period:((busy\:"since the notes got busy" 90\:"the last 90 days" 30\:"the last 30 days" all\:"all time"))' \
                '(-c --category)'{-c+,--category=}'[only one group of tags]:group:_md_reader_groups' \
                '--lang=[the language of the text]:language:((en\:"in English" sv\:"in Swedish" both\:"in both"))' \
                '--without-pass[without what the content pass changed]' \
                '1:folder:_files -W "$my_notes_path" -/' && ret=0
            ;;
        related)
            _arguments $common \
                '(-n --limit)'{-n+,--limit=}'[how many at most]:count:(5 10 20 50)' \
                '1:note:_md_reader_notes' && ret=0
            ;;
        export)
            _arguments $common \
                '(-o --out)'{-o+,--out=}'[writes them there, a new or empty dir]:dir:_files -/' \
                '--have=[not when it is this one]:hash:' \
                '--pull[git pull first, only forward]' && ret=0
            ;;
        read-version)
            _arguments $common \
                '--from=[that version, a blob id]:blob id:' \
                '--lang=[the language it was read in]:language:((en\:"read in English" sv\:"read in Swedish"))' \
                '1:note:_md_reader_notes' && ret=0
            ;;
        state|preview)
            _arguments $common && ret=0
            ;;
    esac
    return ret
}

_md_reader_server() {
    _arguments \
        '(- *)'{-h,--help}'[the help]' \
        '(-p --port)'{-p+,--port=}'[the port on 127.0.0.1]:port:((5070\:"the default" 5071\:"one for a test" 0\:"any free one"))' \
        '--notes=[the notes repo (else $my_notes_path)]:dir:_files -/' \
        '--cache=[where md-reader keeps its cache]:dir:_files -/' \
        '--log=[a log file as well]:file:_files' \
        '--read-only[only look\: nothing is fetched or saved]'
}

# run.mjs takes a value as the next word only
_md_reader_run() {
    _arguments \
        '(- *)'{-h,--help}'[the help]' \
        '--build[build the site also when the build is up to date]' \
        '--no-run[only install and build]' \
        '--no-open[no browser]' \
        '(-p --port)'{-p,--port}'[the port of the server]:port:((5070\:"the default" 5071\:"one for a test"))' \
        '(1)--notes[the notes to read, as the positional]:dir:_files -/' \
        '--read-only[only look\: nothing is fetched or saved]' \
        '--log[a log file as well]:file:_files' \
        '--path[another checkout of md-reader]:dir:_files -/' \
        '--show-cmd[print the commands instead of running them]' \
        '(--notes)1:notes dir:_files -/'
}

_md_reader_make_test_notes() {
    _arguments \
        '(- *)'{-h,--help}'[the help]' \
        '(1)--dir=[where to make it, as the positional]:dir:_files -/' \
        '--force[replace the test repo an earlier run made there]' \
        '--show-cmd[print the git commands instead]' \
        '(--dir)1:dir:_files -/'
}

_md_reader_checks() {
    local -a reply files
    files=(${words[1]:A:h}/playtest_*.py(N))
    (( $#files )) || return 1
    custom_completion_cached "md-reader checks $words[1]" $files -- _md_reader_checks_read $files
    _runner_comma_list checks 'checks' $reply
}

_md_reader_themes() {
    _runner_comma_list themes 'theme' 'dark:gruvbox dark' 'light:gruvbox light'
}

_md_reader_playtest() {
    _py_argparse --only=_md_reader_checks --themes=_md_reader_themes '--lanes=(1 2 4)' \
        '--font=(inter atkinson literata source-serif)' '--widths=(1440,1024,390 360 1440)' \
        '--shots=_files -/' '--notes=_files -/'
}

_md_reader_bench_parts() {
    _runner_comma_list parts 'part' 'notes:opening and scrolling a note' 'list:filters and the search' 'statistics:the charts' 'graph:opening the graph and dragging in it'
}

_md_reader_bench() {
    _py_argparse --only=_md_reader_bench_parts --note=_md_reader_notes '--rounds=(3 7 15)' '--notes=_files -/' 'dir=_files -/'
}

_md_reader_look_note() {
    _py_argparse --note=_md_reader_notes --themes=_md_reader_themes '--widths=(1280 390 1280,390)' '--notes=_files -/' '--out=_files -/' paths=_md_reader_notes
}

_md_reader_themes() {
    _runner_comma_list themes 'theme' 'dark:gruvbox dark' 'light:gruvbox light'
}

_md_reader_test_pc_routes() {
    _py_argparse '--port=(8814 8815)' '--bg=_files -/' 'dir=_files -/'
}

# What the phone app is made with (its sync_data.py runs them): the icons as drawables, the test fixtures
_md_reader_phone_script() {
    local -a list=()
    [[ $words[1] == */phone_icons.ts ]] && list=('--list[the names of the icons, nothing written]')
    _arguments $list \
        '(- *)'{-h,--help}'[the help]' \
        '(1)--out=[the dir to write to, as the positional]:dir:_files -/' \
        '(--out)1:dir:_files -/'
}

custom_completion_script _md_reader_cli md-reader/server/cli.ts
custom_completion_script _md_reader_server md-reader/server/main.ts
custom_completion_script _md_reader_run md-reader/run.sh
custom_completion_script _md_reader_make_test_notes md-reader/scripts/make_test_notes.ts
custom_completion_script _md_reader_phone_script md-reader/scripts/{phone_icons,phone_fixtures}.ts
custom_completion_script _md_reader_playtest md-reader/scripts/playtest.py
custom_completion_script _md_reader_bench md-reader/scripts/bench.py
custom_completion_script _md_reader_look_note md-reader/scripts/look_note.py
custom_completion_script _md_reader_test_pc_routes md-reader/scripts/test_pc_routes.py
