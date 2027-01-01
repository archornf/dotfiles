#!/usr/bin/env bash

# Lists git repos with work that isn't saved upstream yet: modified or untracked
# files, staged but uncommitted changes, stashes, commits that aren't pushed
# (also ones made on a detached HEAD) and unfinished rebases, merges etc.
# Also lists branches that are behind their upstream (or, without one, the
# branch of the same name on the remote), i.e. that have something to pull.
#
#   git_check.sh [-n] [-a|-q] [-p] [-l] [CATEGORY|DIR...]
#
#   CATEGORY  which of the known repos to check (case insensitive, can be combined)
#               all          everything (the default without CATEGORY and DIR)
#               wow          WoW servers, cores and tools
#               wm           window managers and bars
#               term         terminals (also: terminal)
#               dots         wm + term + dmenu, clipmenu and the dotfiles repos
#               other, x     everything that's in none of the categories above,
#                            plus any other repo found in ~/.config
#               config       every repo in ~/.config, whatever its category
#   DIR       where to look for repos, up to 4 levels deep
#   -n        don't fetch first (offline); the ahead/behind counts are then as of
#             the last fetch, and pushing to a URL (like git_push.sh does) doesn't
#             update them, so pushed commits can still show as not pushed
#   -a        also list the clean repos, with their branch (the default)
#   -q        list only the repos with something to commit, push or pull
#   -p, --pull  pull the repos that are only behind without asking (also when
#             stdin isn't a terminal, e.g. from a script or an agent); merged
#             branches are then not offered for deletion
#   -l, --list  only print the repos that would be checked, one per line (no
#             fetch, no checks; the skip warnings still show up)
#   -h, help  show this help
#
# Known repos that don't exist (yet) or aren't git repos are skipped with a warning.
# vmangos (dev/cpp/core) counts as clean when src/shared/Progression.h is its only
# modified file, and its line says so.
# At the end, every repo that has branches behind and nothing else to report (no
# changes, stashes or commits that aren't pushed) is offered for a pull: they're
# listed, then one [y/N] question (y or yes, case insensitive, pulls them all).
# -p pulls them without the question. A branch that isn't checked out (main in
# ioq3 while gfx is, or the other way round) is fast-forwarded to its remote
# branch, unless it has commits of its own or is checked out in another worktree.
# vmangos is offered too, its Progression.h stays modified (a pull that would
# overwrite it fails and is reported). Not asked when stdin isn't a terminal.
# Branches in BEHIND_IGNORED (gfx-dll-backend and trimmed-bevy in benilla,
# benilla-gfx and benilla-trimmed, plus main in the latter two) aren't reported
# as behind their remote unless they are checked out. The same goes for net9-port
# in BloogBot and main in BloogBot_net9 (one branch per clone), and for master and
# main in the AzerothCore and TrinityCore NPCBots forks (npcbots_3.3.5 is used).
# Branches matching PR_BRANCHES (fix/* and fix-*, in every repo: pull requests,
# pushed to my fork and often tracking upstream/master) aren't reported as
# behind or ahead of their upstream unless they are checked out; commits of
# theirs that are on no remote still are.
# Merged branches (PR_BRANCHES too) are offered for deletion before the pull, one
# [y/N] question each. Merged: the default branch of a remote (origin/master,
# upstream/master) has all their changes, also cherry-picked or squashed. Never
# offered: master and main, whatever the default branch is, a branch with an open
# pull request from or into it (deleting it on the remote would close that; asked
# from GitHub, so only for repos with a token), one that is checked out, a default
# branch and those in BEHIND_IGNORED. DELETE_BRANCHES sets whether the local
# branch, the one on origin or both are deleted. Not asked with -n or -p,
# or when stdin isn't a terminal.
# A fetch that takes longer than $GIT_CHECK_TIMEOUT seconds (default 60) is
# stopped and warned about.
# Worktrees of one repo (benilla-trimmed is one of benilla's) share its refs, so
# they're fetched once, through the first of them.
# Exits with 1 if any repo has something to commit, push or pull, and with 2 on
# an unknown option, category or directory.

RESET='\033[0m'
RED='\033[31m'
GREEN='\033[32m'
YELLOW='\033[33m'
BLUE='\033[34m'
MAGENTA='\033[35m'
CYAN='\033[36m'
DARKGRAY='\033[90m'

usage() { sed -n '3,/^$/s/^# \{0,1\}//p' "$0"; }

fetch_timeout=${GIT_CHECK_TIMEOUT:-60}
code_root_dir=${code_root_dir:-$HOME}
my_notes_path=${my_notes_path:-$HOME/Documents/my_notes}
WM_REPOS=(
    "$HOME/.config/awesome"
    "$HOME/.config/dwm"
    "$HOME/.config/dwmblocks"
    "$code_root_dir/dev/rs/dwmr"
    "$code_root_dir/dev/rs/dwmblocksr"
    "$code_root_dir/dev/c/dwmc"
    "$code_root_dir/dev/c/dwmblocksc"
)
TERM_REPOS=(
    "$HOME/.config/st"
    "$code_root_dir/dev/rs/wezterm"
    "$code_root_dir/dev/c/WecTerm"
)
# 'dots' is these plus WM_REPOS and TERM_REPOS
DOTS_REPOS=(
    "$HOME/.config/dmenu"
    "$HOME/.config/clipmenu"
    "$HOME/Downloads/dotfiles"
    "$HOME/Downloads/dots"
    "$code_root_dir/dev/x/windows_dots"
)
WOW_REPOS=(
    "$code_root_dir/dev/wow/my_wow"
    "$code_root_dir/dev/rs/azerothcore-wotlk-rs"
    "$code_root_dir/dev/rs/mangos-tbc-rs"
    "$code_root_dir/dev/rs/mangos-classic-rs"
    "$code_root_dir/dev/rs/trinitycore-rs"
    "$code_root_dir/dev/rs/vmangos-rs"
    "$code_root_dir/dev/rs/mangos-zero-rs"
    "$code_root_dir/dev/cs/mangos-tbc-cs"
    "$code_root_dir/dev/cs/mangos-classic-cs"
    "$code_root_dir/dev/go/mangos-classic-go"
    "$code_root_dir/dev/go/mangos-tbc-go"
    "$code_root_dir/dev/go/vmangos-go"
    "$code_root_dir/dev/cs/trinitycore-cs"
    "$code_root_dir/dev/cs/vmangos_cs"
    "$code_root_dir/dev/cs/azerothcore-wotlk-cs"
    "$code_root_dir/dev/cpp/AzerothCore-wotlk-with-NPCBots"
    "$code_root_dir/dev/cpp/TrinityCore-3.3.5-with-NPCBots"
    "$code_root_dir/dev/cpp/mangos-tbc"
    "$code_root_dir/dev/cpp/mangos-tbc/src/modules/PlayerBots"
    "$code_root_dir/dev/cpp/mangos-classic"
    "$code_root_dir/dev/cpp/mangos-classic/src/modules/PlayerBots"
    "$code_root_dir/dev/cpp/server"
    "$code_root_dir/dev/cpp/core"
    "$code_root_dir/dev/cpp/azerothcore-wotlk"
    "$code_root_dir/dev/cpp/azerothcore-wotlk-playerbots"
    "$code_root_dir/dev/cpp/azerothcore-wotlk-playerbots/modules/mod-playerbots"
    "$code_root_dir/dev/wow/benilla"
    "$code_root_dir/dev/wow/benilla-gfx"
    "$code_root_dir/dev/wow/benilla-trimmed"
    "$code_root_dir/dev/wow/cenilla"
    "$code_root_dir/dev/cs/mangos-zero-cs"
    "$code_root_dir/dev/cpp/mangoszero_database"
    "$code_root_dir/dev/cpp/classic-db"
    "$code_root_dir/dev/cpp/tbc-db"
    "$code_root_dir/dev/wow/my_wow_docs"
    "$code_root_dir/dev/wow/WebWoWViewer"
    "$code_root_dir/dev/wow/WebWowViewerCpp"
    "$code_root_dir/dev/wow/WoW-Spell-Editor"
    "$code_root_dir/dev/wow/wowmapview"
    "$code_root_dir/dev/wow/wowmapviewer"
    "$code_root_dir/dev/wow/wowser"
    "$code_root_dir/dev/cs/WowBot"
    "$code_root_dir/dev/cs/BloogBot"
    "$code_root_dir/dev/cs/BloogBot_net9"
    "$code_root_dir/dev/cs/AmeisenBotX"
    "$code_root_dir/dev/go/wotlk-sim"
    "$code_root_dir/dev/wow/azerothcore_lua_scripts"
    "$code_root_dir/dev/wow/wow_addons"
)
# vmangos has this file modified locally; when it's the only modified file the repo counts as clean
VMANGOS_REPO="$code_root_dir/dev/cpp/core"
VMANGOS_LOCAL_FILE=src/shared/Progression.h
# Never offered for deletion, in any repo, also when another branch is the default one
MAIN_BRANCHES=(master main)
# Side branches that are left behind their remote on purpose: not reported as behind unless checked out
BENILLA_SIDE_BRANCHES="gfx-dll-backend trimmed-bevy"
# benilla-gfx and benilla-trimmed never check out main, it's followed in benilla
BENILLA_COPY_SIDE_BRANCHES="$BENILLA_SIDE_BRANCHES main"
declare -A BEHIND_IGNORED=(
    ["$code_root_dir/dev/wow/benilla"]="$BENILLA_SIDE_BRANCHES"
    ["$code_root_dir/dev/wow/benilla-gfx"]="$BENILLA_COPY_SIDE_BRANCHES"
    ["$code_root_dir/dev/wow/benilla-trimmed"]="$BENILLA_COPY_SIDE_BRANCHES"
    ["$code_root_dir/dev/cs/BloogBot"]="net9-port"
    ["$code_root_dir/dev/cs/BloogBot_net9"]="main"
    ["$code_root_dir/dev/cpp/AzerothCore-wotlk-with-NPCBots"]="${MAIN_BRANCHES[*]}"
    ["$code_root_dir/dev/cpp/TrinityCore-3.3.5-with-NPCBots"]="${MAIN_BRANCHES[*]}"
)
# Pull request branches (glob patterns), in every repo: pushed to my fork, they track the upstream they're meant for
# and stay ahead of / behind it until merged; not reported against it unless checked out
PR_BRANCHES=("fix/*" "fix-*")
# What a yes to the question about a merged branch deletes, a bitmask: DELETE_LOCAL the local branch, DELETE_REMOTE
# the one on DELETE_FROM, both with |; 0 asks about none
DELETE_LOCAL=1
DELETE_REMOTE=2
DELETE_BRANCHES=$((DELETE_LOCAL | DELETE_REMOTE))
DELETE_FROM=origin
# 'other' is these plus the repos in OTHER_DIRS that are in no other category
OTHER_REPOS=(
    "$code_root_dir/dev/x/utils"
    "$code_root_dir/dev/cs/my_cs"
    "$code_root_dir/dev/cs/my_csharp"
    "$code_root_dir/dev/py/my_py"
    "$code_root_dir/dev/rs/my_rust"
    "$code_root_dir/dev/x/gfx"
    "$code_root_dir/dev/x/anim"
    "$code_root_dir/dev/cpp/space"
    "$code_root_dir/dev/cpp/my_cplusplus"
    "$code_root_dir/dev/py/wander_nodes_util"
    "$code_root_dir/dev/cpp/stk-code"
    "$code_root_dir/dev/sql/my_sql"
    "$code_root_dir/dev/c/ioq3"
    "$code_root_dir/dev/rs/ioq3-rs"
    "$code_root_dir/dev/rs/openjk-rs"
    "$code_root_dir/dev/rs/rim"
    "$code_root_dir/dev/js/my_ts"
    "$code_root_dir/dev/js/my_js"
    "$code_root_dir/dev/c/my_c"
    "$code_root_dir/dev/c/d2x"
    "$code_root_dir/dev/c/neovim"
    "$code_root_dir/dev/java/my_java"
    "$code_root_dir/dev/cpp/KeyCastOW"
    "$code_root_dir/dev/cpp/OpenJK"
    "$code_root_dir/dev/go/my_go"
    "$code_root_dir/dev/go/OpenDiablo2"
    "$code_root_dir/dev/lua/my_lua"
    "$code_root_dir/code/ml/llama2.c"
    "$code_root_dir/code/ml/llama3.2.c"
    "$my_notes_path"
)
OTHER_DIRS=(
    "$HOME/.config"
)

GITHUB_API=${GITHUB_API_URL:-https://api.github.com}
# owner and name of a GitHub remote URL
GITHUB_URL_RE='github\.com[:/]([^/]+)/([^/]+)$'
# separates the fields of a line; not whitespace, so read keeps the empty ones
SEP=$'\x1f'

fetch=true
# list the clean repos too (-a), -q turns it off
show_all=true
# pull what is only behind without asking (-p / --pull)
auto_pull=false
# only print the repos (-l / --list)
list_only=false
declare -A want=()
dirs=()
for arg; do
    case ${arg,,} in
        help|--help|-h) usage; exit 0 ;;
        all) want=([wm]=1 [term]=1 [dots]=1 [wow]=1 [other]=1) ;;
        wow|wm|dots|other) want[${arg,,}]=1 ;;
        term|terminal) want[term]=1 ;;
        x) want[other]=1 ;;
        config) dirs+=("$HOME/.config") ;;
        --pull|-pull) auto_pull=true ;;
        --list|-list) list_only=true ;;
        -*)
            opts=${arg#-}
            for ((i = 0; i < ${#opts}; i++)); do
                case ${opts:i:1} in
                    n) fetch=false ;;
                    a) show_all=true ;;
                    q) show_all=false ;;
                    p) auto_pull=true ;;
                    l) list_only=true ;;
                    h|H) usage; exit 0 ;;
                    *) printf "unknown option: %s\n\n" "$arg" >&2; usage >&2; exit 2 ;;
                esac
            done
            ;;
        *)
            # absolute, so a repo reached through a relative path isn't listed twice
            dir=$(CDPATH='' cd -- "$arg" 2>/dev/null && pwd) || {
                printf "unknown category or directory: %s (see -h)\n" "$arg" >&2
                exit 2
            }
            dirs+=("$dir")
            ;;
    esac
done
((${#want[@]} == 0 && ${#dirs[@]} == 0)) && want=([wm]=1 [term]=1 [dots]=1 [wow]=1 [other]=1)
[ -n "${want[dots]}" ] && want[wm]=1 want[term]=1

warn() { printf "%b[warn] %s%b\n" "$YELLOW" "$1" "$RESET"; }

# Prints the repos in the dir, up to 4 levels deep (so their .git up to 5)
find_repos() {
    find "$1" -maxdepth 5 -name .git \( -type d -o -type f \) -prune -printf '%h\n' 2>/dev/null | LC_ALL=C sort
}

repos=()
declare -A seen=()
add_repo() {
    local repo=$1
    [ -n "${seen[$repo]}" ] && return
    seen[$repo]=1
    if [ ! -d "$repo" ]; then
        warn "${repo/#$HOME/\~} doesn't exist, skipping"
    elif [ ! -e "$repo/.git" ]; then
        warn "${repo/#$HOME/\~} is not a git repo, skipping"
    else
        repos+=("$repo")
    fi
}

for dir in "${dirs[@]}"; do
    while read -r repo; do add_repo "$repo"; done < <(find_repos "$dir")
done
[ -n "${want[wm]}" ] && for repo in "${WM_REPOS[@]}"; do add_repo "$repo"; done
[ -n "${want[term]}" ] && for repo in "${TERM_REPOS[@]}"; do add_repo "$repo"; done
[ -n "${want[dots]}" ] && for repo in "${DOTS_REPOS[@]}"; do add_repo "$repo"; done
[ -n "${want[wow]}" ] && for repo in "${WOW_REPOS[@]}"; do add_repo "$repo"; done
if [ -n "${want[other]}" ]; then
    for repo in "${OTHER_REPOS[@]}"; do add_repo "$repo"; done
    # repos of the other categories found in OTHER_DIRS aren't 'other', so mark them as seen
    for repo in "${WM_REPOS[@]}" "${TERM_REPOS[@]}" "${DOTS_REPOS[@]}" "${WOW_REPOS[@]}"; do
        seen[$repo]=1
    done
    for dir in "${OTHER_DIRS[@]}"; do
        while read -r repo; do add_repo "$repo"; done < <(find_repos "$dir")
    done
fi

if $list_only; then
    ((${#repos[@]} > 0)) && printf '%s\n' "${repos[@]}"
    exit 0
fi

# True if the repo is vmangos and $VMANGOS_LOCAL_FILE is its only modified (not staged) file
only_vmangos_local_file() {
    [ "$(cd "$1" 2>/dev/null && pwd -P)" = "$(cd "$VMANGOS_REPO" 2>/dev/null && pwd -P)" ] &&
        [ "$(git -C "$1" diff --name-only)" = "$VMANGOS_LOCAL_FILE" ]
}

# Prints the repo's entry in the associative array named $1, keyed by repo dir
# (BEHIND_IGNORED), nothing if it has none
repo_entry() {
    local -n entries=$1
    local key real
    real=$(cd "$2" 2>/dev/null && pwd -P)
    for key in "${!entries[@]}"; do
        [ "$real" = "$(cd "$key" 2>/dev/null && pwd -P)" ] && echo "${entries[$key]}"
    done
}

# True when the branch ($1) matches one of the glob patterns ($2...)
matches_any() {
    local branch=$1 pat
    shift
    for pat in "$@"; do
        [[ $branch == $pat ]] && return 0
    done
    return 1
}

# Prints the dir of the worktree the branch is checked out in, nothing if there is none
branch_worktree() { git -C "$1" for-each-ref --format='%(worktreepath)' "refs/heads/$2"; }

# Sets report to one line per problem in the repo, empty if it is clean. When being
# behind is all there is to report, also sets pulls to the branches to pull, one
# line each with these fields, separated by $SEP; else pulls is empty:
#   its behind line, the remote, the branch, the ref to fast-forward it to
# The checked-out branch has no ref, it gets a git pull (of the branch of the same
# name on the remote, or a plain one when the branch is empty: it has an upstream)
check_repo() {
    local repo=$1 n branch branch_ref upstream upstream_ref ahead behind remote gitdir op ignored current from is_pr text
    local -a out=() found_pulls=()
    local n_behind=0

    n=$(git -C "$repo" diff --name-only | wc -l)
    ((n > 0)) && ! only_vmangos_local_file "$repo" && out+=("${YELLOW}$n modified file(s) not staged${RESET}")
    n=$(git -C "$repo" ls-files --others --exclude-standard | wc -l)
    ((n > 0)) && out+=("${YELLOW}$n untracked file(s)${RESET}")
    n=$(git -C "$repo" diff --cached --name-only | wc -l)
    ((n > 0)) && out+=("${YELLOW}$n staged file(s) not committed${RESET}")
    n=$(git -C "$repo" stash list | wc -l)
    ((n > 0)) && out+=("${YELLOW}$n stash(es)${RESET}")
    gitdir=$(git -C "$repo" rev-parse --absolute-git-dir)
    for op in rebase-merge:rebase rebase-apply:rebase/am MERGE_HEAD:merge \
        CHERRY_PICK_HEAD:cherry-pick REVERT_HEAD:revert BISECT_LOG:bisect; do
        [ -e "$gitdir/${op%%:*}" ] && out+=("${YELLOW}${op#*:} in progress${RESET}")
    done

    if [ -z "$(git -C "$repo" remote)" ]; then
        out+=("${RED}no remote, nothing is pushed anywhere${RESET}")
    else
        ignored=" $(repo_entry BEHIND_IGNORED "$repo") "
        current=$(git -C "$repo" symbolic-ref -q --short HEAD)
        while read -r branch upstream_ref upstream; do
            branch_ref=refs/heads/$branch
            is_pr=''
            [ "$branch" != "$current" ] && matches_any "$branch" "${PR_BRANCHES[@]}" && is_pr=1
            if [ -n "$upstream" ] && git -C "$repo" rev-parse -q --verify "$upstream_ref" >/dev/null; then
                read -r ahead behind < <(git -C "$repo" rev-list --left-right --count "$branch_ref...$upstream_ref")
                remote=$(git -C "$repo" config "branch.$branch.remote") from=''
                if [ -n "$is_pr" ]; then
                    # ahead of the upstream it's meant for: only commits that aren't on my fork either count
                    ahead=$(git -C "$repo" rev-list --count "$branch_ref" --not --remotes)
                    ((ahead > 0)) && out+=("${RED}$branch: $ahead commit(s) not on any remote (pull request branch)${RESET}")
                elif [[ $upstream_ref == refs/remotes/* ]]; then
                    ((ahead > 0)) && out+=("${RED}$branch: $ahead commit(s) not pushed to $upstream${RESET}")
                else
                    # tracks a local branch, so being ahead of it says nothing about the remotes
                    ahead=$(git -C "$repo" rev-list --count "$branch_ref" --not --remotes)
                    ((ahead > 0)) && out+=("${RED}$branch: $ahead commit(s) not on any remote (tracks local $upstream)${RESET}")
                fi
            else
                # no upstream: commits that aren't on any remote branch
                ahead=$(git -C "$repo" rev-list --count "$branch_ref" --not --remotes)
                ((ahead > 0)) && out+=("${RED}$branch: $ahead commit(s) not on any remote (no upstream)${RESET}")
                # and whether the branch of the same name on the remote (origin first) has moved on
                upstream='' behind=0 from=''
                for remote in origin $(git -C "$repo" remote); do
                    if git -C "$repo" rev-parse -q --verify "refs/remotes/$remote/$branch" >/dev/null; then
                        upstream=$remote/$branch from=$branch upstream_ref=refs/remotes/$remote/$branch
                        behind=$(git -C "$repo" rev-list --count "$branch_ref..refs/remotes/$upstream")
                        break
                    fi
                done
            fi
            [[ ($ignored == *" $branch "* && $branch != "$current") || -n $is_pr ]] && behind=0
            if ((behind > 0)); then
                text="$branch: $behind commit(s) behind $upstream"
                out+=("${MAGENTA}$text${RESET}")
                n_behind=$((n_behind + 1))
                if [ "$branch" = "$current" ]; then
                    found_pulls+=("$text$SEP$remote$SEP$from$SEP")
                elif [ -z "$(branch_worktree "$repo" "$branch")" ] &&
                    git -C "$repo" merge-base --is-ancestor "$branch_ref" "$upstream_ref"; then
                    found_pulls+=("$text$SEP$remote$SEP$branch$SEP$upstream_ref")
                fi
            fi
        done < <(git -C "$repo" for-each-ref refs/heads --format='%(refname:short) %(upstream) %(upstream:short)')
        # commits made on a detached HEAD are on no branch, so the loop above misses them
        if ! git -C "$repo" symbolic-ref -q HEAD >/dev/null; then
            ahead=$(git -C "$repo" rev-list --count HEAD --not --branches --remotes)
            ((ahead > 0)) && out+=("${RED}detached HEAD: $ahead commit(s) on no branch or remote${RESET}")
        fi
    fi

    pulls=''
    ((${#found_pulls[@]} > 0 && ${#out[@]} == n_behind)) && pulls=$(printf '%s\n' "${found_pulls[@]}")
    report=''
    ((${#out[@]} > 0)) && report=$(printf '    %b\n' "${out[@]}")
}

# Prints the ref of every remote's default branch (refs/remotes/origin/master)
default_refs() {
    local remote ref
    for remote in $(git -C "$1" remote); do
        # HEAD isn't set for a remote that was added later, or by an older git
        for ref in "$(git -C "$1" symbolic-ref -q "refs/remotes/$remote/HEAD")" "refs/remotes/$remote"/{main,master}; do
            [ -n "$ref" ] && git -C "$1" rev-parse -q --verify "$ref" >/dev/null && { echo "$ref"; break; }
        done
    done
}

# Prints the first of the refs $3... that has everything in ref $2: its commits, the same
# changes as other commits (cherry-picked), or all it changes (squashed); fails if none has
merged_into() {
    local repo=$1 ref=$2 target cherry tree
    shift 2
    for target; do
        git -C "$repo" merge-base --is-ancestor "$ref" "$target" && { echo "$target"; return; }
    done
    for target; do
        # git cherry leaves merge commits out, so with any of them only the merge below can tell
        if [ "$(git -C "$repo" rev-list --count --merges "$target..$ref")" = 0 ] &&
            cherry=$(git -C "$repo" cherry "$target" "$ref") && [[ $'\n'$cherry != *$'\n+'* ]]; then
            echo "$target"
            return
        fi
        # merging it (in memory only) would change nothing
        if tree=$(git -C "$repo" merge-tree --write-tree "$target" "$ref" 2>/dev/null) &&
            [ "$tree" = "$(git -C "$repo" rev-parse "$target^{tree}")" ]; then
            echo "$target"
            return
        fi
    done
    return 1
}

# Prints the merged branches of the repo that could be deleted, one line each: the
# branch, $SEP and the default branch it's in. Open pull requests aren't checked here
merged_branches() {
    local repo=$1 branch target ignored remote_ref
    local -a defaults
    mapfile -t defaults < <(default_refs "$repo")
    ((${#defaults[@]} > 0)) || return
    ignored=" $(repo_entry BEHIND_IGNORED "$repo") "
    while read -r branch; do
        [[ $ignored == *" $branch "* ]] && continue
        matches_any "$branch" "${MAIN_BRANCHES[@]}" && continue
        for target in "${defaults[@]}"; do
            [ "${target#refs/remotes/*/}" = "$branch" ] && continue 2
        done
        [ -n "$(branch_worktree "$repo" "$branch")" ] && continue
        target=$(merged_into "$repo" "refs/heads/$branch" "${defaults[@]}") || continue
        # the remote one can have commits the local one doesn't
        remote_ref=refs/remotes/$DELETE_FROM/$branch
        if git -C "$repo" rev-parse -q --verify "$remote_ref" >/dev/null; then
            merged_into "$repo" "$remote_ref" "${defaults[@]}" >/dev/null || continue
        fi
        echo "$branch$SEP${target#refs/remotes/}"
    done < <(git -C "$repo" for-each-ref refs/heads --format='%(refname:short)')
}

# Prints the name of the env var holding the token for a GitHub remote URL,
# nothing if there isn't one (same mapping as git_push.sh)
token_var() {
    [[ $1 =~ $GITHUB_URL_RE ]] || return
    [ "${BASH_REMATCH[2]%.git}" = my_notes ] && { echo GITHUB_TOKEN; return; }
    case ${BASH_REMATCH[1]} in
        ornfelt|sveawebpay|rewow) echo GITHUB_TOKEN ;;
        archornf) echo ALT_GITHUB_TOKEN ;;
    esac
}

# Fetches every remote of the repo, never prompting for credentials: private
# GitHub repos get the owner's token through a credential helper that reads it
# from the environment, so it doesn't show up in the process list. The empty
# helper first drops the configured ones (gh, a credential manager), so a
# stored login can't answer before it.
fetch_repo() {
    local repo=$1 remote var status failed=false timed_out=false
    for remote in $(git -C "$repo" remote); do
        var=$(token_var "$(git -C "$repo" remote get-url "$remote")")
        if [ -n "$var" ] && [ -n "${!var}" ]; then
            GIT_CHECK_TOKEN=${!var} GIT_TERMINAL_PROMPT=0 timeout "$fetch_timeout" git -C "$repo" \
                -c credential.helper= \
                -c 'credential.https://github.com.helper=!f() { echo username=x-access-token; echo "password=$GIT_CHECK_TOKEN"; }; f' \
                fetch --quiet "$remote" 2>/dev/null
        else
            GIT_TERMINAL_PROMPT=0 timeout "$fetch_timeout" git -C "$repo" fetch --quiet "$remote" 2>/dev/null
        fi
        status=$?
        ((status == 124)) && timed_out=true
        ((status != 0)) && failed=true
    done
    if $timed_out; then
        warn "fetch timed out after ${fetch_timeout}s for ${repo/#$HOME/\~}"
    elif $failed; then
        warn "fetch failed for ${repo/#$HOME/\~}"
    fi
}

# Runs git $3... in the repo $1, with the token for its remote $2 like fetch_repo
git_with_token() {
    local repo=$1 remote=$2 var
    shift 2
    var=$(token_var "$(git -C "$repo" remote get-url "$remote" 2>/dev/null)")
    if [ -n "$var" ] && [ -n "${!var}" ]; then
        GIT_CHECK_TOKEN=${!var} GIT_TERMINAL_PROMPT=0 git -C "$repo" \
            -c credential.helper= \
            -c 'credential.https://github.com.helper=!f() { echo username=x-access-token; echo "password=$GIT_CHECK_TOKEN"; }; f' \
            "$@"
    else
        GIT_TERMINAL_PROMPT=0 git -C "$repo" "$@"
    fi
}

# Pulls the repo's checked-out branch; the remote and branch are only named when the
# branch has no upstream (branch empty: a plain git pull)
pull_repo() {
    local repo=$1 remote=$2 branch=$3
    local -a args=()
    [ -n "$branch" ] && args=("$remote" "$branch")
    git_with_token "$repo" "$remote" pull "${args[@]}"
}

# Asks GitHub for the branch on the repo's DELETE_FROM remote: sets remote_commit to
# the commit it's at (empty: it isn't there) and open_prs to the number of open pull
# requests from it (to any repo, e.g. the upstream) and into it. Fails if it can't tell
github_branch() {
    local repo=$1 branch=$2 url var owner name body reply
    # $owner etc. are GraphQL's variables
    # shellcheck disable=SC2016
    local query='query($owner:String!,$name:String!,$ref:String!,$branch:String!){repository(owner:$owner,name:$name){'\
'ref(qualifiedName:$ref){target{oid} from:associatedPullRequests(states:OPEN){totalCount}} '\
'into:pullRequests(baseRefName:$branch,states:OPEN){totalCount}}}'
    # all of the reply, so an error or anything unexpected counts as not known
    local re='^\{"data":\{"repository":\{"ref":(null|\{"target":\{"oid":"([0-9a-f]+)"\},"from":\{"totalCount":([0-9]+)\}\}),'
    re+='"into":\{"totalCount":([0-9]+)\}\}\}\}$'
    url=$(git -C "$repo" remote get-url "$DELETE_FROM" 2>/dev/null)
    var=$(token_var "$url")
    [ -n "$var" ] && [ -n "${!var}" ] && [[ $url =~ $GITHUB_URL_RE ]] || return 1
    owner=${BASH_REMATCH[1]} name=${BASH_REMATCH[2]%.git}
    branch=${branch//\"/\\\"}
    body=$(printf '{"query":"%s","variables":{"owner":"%s","name":"%s","ref":"refs/heads/%s","branch":"%s"}}' \
        "$query" "$owner" "$name" "$branch" "$branch")
    # the token through stdin, so it doesn't show up in the process list
    reply=$(curl --silent --max-time "$fetch_timeout" --config - --data "$body" "$GITHUB_API/graphql" \
        <<< "header = \"Authorization: Bearer ${!var}\"") || return 1
    [[ $reply =~ $re ]] || return 1
    remote_commit=${BASH_REMATCH[2]}
    open_prs=$((${BASH_REMATCH[3]:-0} + BASH_REMATCH[4]))
}

# True for a yes to the question $1; anything else, also nothing, is a no
confirm() {
    local answer
    read -r -p "$1 [y/N] " answer
    answer="$(printf '%s' "$answer" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
    [ "$answer" = y ] || [ "$answer" = yes ]
}

# Deletes the branch as DELETE_BRANCHES says, on the remote only when it's still at
# commit $3 (empty: it isn't there). The remote one first: if that fails the local one
# stays, so the next run asks again
delete_branch() {
    local repo=$1 branch=$2 commit=$3 local_commit
    if ((DELETE_BRANCHES & DELETE_REMOTE)) && [ -n "$commit" ]; then
        if ! git_with_token "$repo" "$DELETE_FROM" push --quiet --force-with-lease="refs/heads/$branch:$commit" \
            "$DELETE_FROM" ":refs/heads/$branch"; then
            printf "    %bcouldn't delete it on %s%b\n" "$RED" "$DELETE_FROM" "$RESET"
            return 1
        fi
        printf "    %bdeleted on %s%b %b(was %s)%b\n" "$GREEN" "$DELETE_FROM" "$RESET" "$DARKGRAY" "$commit" "$RESET"
    fi
    if ((DELETE_BRANCHES & DELETE_LOCAL)); then
        local_commit=$(git -C "$repo" rev-parse "refs/heads/$branch")
        # -D: -d refuses a branch that was cherry-picked, or merged into another branch than the checked-out one
        if ! git -C "$repo" branch --quiet -D "$branch"; then
            printf "    %bcouldn't delete it locally%b\n" "$RED" "$RESET"
            return 1
        fi
        printf "    %bdeleted locally%b %b(was %s)%b\n" "$GREEN" "$RESET" "$DARKGRAY" "$local_commit" "$RESET"
    fi
}

# Asks for every merged branch without an open pull request if it should be deleted
offer_deletes() {
    local repo name line branch target where common_dir
    local -a merged
    # by git dir and branch: worktrees of one repo share their branches
    local -A asked=()
    for repo in "${repos[@]}"; do
        name=${repo/#$HOME/\~}
        mapfile -t merged < <(merged_branches "$repo")
        ((${#merged[@]} > 0)) || continue
        common_dir=$(git -C "$repo" rev-parse --path-format=absolute --git-common-dir)
        for line in "${merged[@]}"; do
            IFS=$SEP read -r branch target <<< "$line"
            [ -n "${asked[$common_dir$SEP$branch]}" ] && continue
            asked[$common_dir$SEP$branch]=1
            if ! github_branch "$repo" "$branch"; then
                warn "$name: $branch is merged, but its pull requests couldn't be looked up, so it isn't offered for deletion"
                continue
            fi
            ((open_prs > 0)) && continue
            # changed since the fetch: what's there now may not be merged
            [ -n "$remote_commit" ] &&
                [ "$remote_commit" != "$(git -C "$repo" rev-parse -q --verify "refs/remotes/$DELETE_FROM/$branch")" ] && continue
            where=''
            ((DELETE_BRANCHES & DELETE_LOCAL)) && where=locally
            ((DELETE_BRANCHES & DELETE_REMOTE)) && [ -n "$remote_commit" ] && where+="${where:+ and }on $DELETE_FROM"
            [ -n "$where" ] || continue
            printf "\n%b%s%b %s %b(merged into %s, no open pull request)%b\n" "$BLUE" "$name" "$RESET" "$branch" \
                "$DARKGRAY" "$target" "$RESET"
            if confirm "    Delete it $where?"; then
                delete_branch "$repo" "$branch" "$remote_commit"
                update_repo "$repo"
            fi
        done
    done
}

# Pulls everything in the repo's pulls: the checked-out branch with git pull, the
# others by a fast-forward to what was fetched. Fails if one of them did
pull_branches() {
    local repo=$1 text remote branch ref failed=false
    while IFS=$SEP read -r text remote branch ref <&3; do
        if [ -z "$ref" ]; then
            if pull_repo "$repo" "$remote" "$branch"; then
                printf "    %bpulled%b\n" "$GREEN" "$RESET"
            else
                failed=true
            fi
        # a fetch from the repo itself: refuses anything but a fast-forward, and a checked-out branch
        elif git -C "$repo" fetch --quiet . "$ref:refs/heads/$branch"; then
            printf "    %b%s fast-forwarded to %s%b\n" "$GREEN" "$branch" "${ref#refs/*/}" "$RESET"
        else
            failed=true
        fi
    done 3<<< "${repo_pulls[$repo]}"
    ! $failed
}

# Offers the repos that are only behind for a pull, one question for all of them
offer_pulls() {
    local repo texts pulled=0 failed=0
    local -a pull_repos=()
    for repo in "${repos[@]}"; do
        [ -n "${repo_pulls[$repo]}" ] && pull_repos+=("$repo")
    done
    ((${#pull_repos[@]} > 0)) || return
    printf "\n%b%d repo(s) only behind their remote, with nothing to commit or push:%b\n" "$CYAN" "${#pull_repos[@]}" "$RESET"
    for repo in "${pull_repos[@]}"; do
        texts=$(cut -d "$SEP" -f 1 <<< "${repo_pulls[$repo]}")
        texts=${texts//$'\n'/, }
        only_vmangos_local_file "$repo" && texts+=", $VMANGOS_LOCAL_FILE stays modified"
        printf "    %b%s%b %b(%s)%b\n" "$BLUE" "${repo/#$HOME/\~}" "$RESET" "$DARKGRAY" "$texts" "$RESET"
    done
    if ! $auto_pull && ! confirm "Pull them?"; then
        printf "%bNot pulled.%b\n" "$DARKGRAY" "$RESET"
        return
    fi
    for repo in "${pull_repos[@]}"; do
        printf "%b%s%b\n" "$BLUE" "${repo/#$HOME/\~}" "$RESET"
        if pull_branches "$repo"; then
            pulled=$((pulled + 1))
        else
            printf "    %bpull failed for %s%b\n" "$RED" "${repo/#$HOME/\~}" "$RESET"
            failed=$((failed + 1))
        fi
        update_repo "$repo"
    done
    printf "\n%bPulled %d of %d repo(s)%b" "$CYAN" "$pulled" "${#pull_repos[@]}" "$RESET"
    if ((failed > 0)); then printf "%b, %d failed.%b\n" "$RED" "$failed" "$RESET"; else printf "%b.%b\n" "$CYAN" "$RESET"; fi
}

# Fetch all repos in parallel, so the ahead/behind counts match the remotes
if $fetch; then
    # worktrees of one repo share its refs, and two fetches into the same refs at
    # once fail ("cannot lock ref"), so each git dir is fetched once
    declare -A fetched_git_dirs=()
    for repo in "${repos[@]}"; do
        common_dir=$(git -C "$repo" rev-parse --path-format=absolute --git-common-dir)
        [ -n "${fetched_git_dirs[$common_dir]+x}" ] && continue
        fetched_git_dirs[$common_dir]=1
        fetch_repo "$repo" &
    done
    wait
fi

# the repos with something to report, and what can be pulled in the ones that are only behind (check_repo's pulls)
declare -A dirty_repos=() repo_pulls=()

# Checks the repo and notes the result in dirty_repos and repo_pulls
update_repo() {
    check_repo "$1"
    unset 'dirty_repos[$1]'
    [ -n "$report" ] && dirty_repos[$1]=1
    repo_pulls[$1]=$pulls
}

total=0
for repo in "${repos[@]}"; do
    total=$((total + 1))
    update_repo "$repo"
    name=${repo/#$HOME/\~}
    if [ -n "$report" ]; then
        printf "%b%s%b %b(%s)%b\n%s\n" "$BLUE" "$name" "$RESET" "$DARKGRAY" \
            "$(git -C "$repo" rev-parse --abbrev-ref HEAD 2>/dev/null)" "$RESET" "$report"
        only_vmangos_local_file "$repo" &&
            printf "    %bonly %s modified, expected for vmangos (not counted)%b\n" "$DARKGRAY" "$VMANGOS_LOCAL_FILE" "$RESET"
    elif $show_all; then
        if only_vmangos_local_file "$repo"; then
            printf "%b%s%b %b(%s)%b %bok, in sync%b %b(only %s modified, expected for vmangos)%b\n" "$BLUE" "$name" "$RESET" \
                "$DARKGRAY" "$(git -C "$repo" rev-parse --abbrev-ref HEAD 2>/dev/null)" "$RESET" "$GREEN" "$RESET" \
                "$DARKGRAY" "$VMANGOS_LOCAL_FILE" "$RESET"
        else
            printf "%b%s%b %b(%s)%b %bok, clean and in sync%b\n" "$BLUE" "$name" "$RESET" "$DARKGRAY" \
                "$(git -C "$repo" rev-parse --abbrev-ref HEAD 2>/dev/null)" "$RESET" "$GREEN" "$RESET"
        fi
    fi
done

if ((total == 0)); then
    printf "%bNo git repos found.%b\n" "$YELLOW" "$RESET"
elif ((${#dirty_repos[@]} == 0)); then
    printf "%bAll %d repo(s) are clean and in sync.%b\n" "$GREEN" "$total" "$RESET"
else
    printf "\n%b%d of %d repo(s) have changes to commit, push or pull.%b\n" "$YELLOW" "${#dirty_repos[@]}" "$total" "$RESET"
    $fetch || printf "%bNot fetched (-n), ahead/behind counts are as of the last fetch.%b\n" "$DARKGRAY" "$RESET"
fi

was_dirty=${#dirty_repos[@]}
if $fetch && ! $auto_pull && [ -t 0 ] && ((DELETE_BRANCHES & (DELETE_LOCAL | DELETE_REMOTE))); then offer_deletes; fi
if $auto_pull || [ -t 0 ]; then offer_pulls; fi

((${#dirty_repos[@]} > 0)) && exit 1
((was_dirty > 0)) && printf "%bAll %d repo(s) are now clean and in sync.%b\n" "$GREEN" "$total" "$RESET"
exit 0
