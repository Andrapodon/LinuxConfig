#
# ~/.bashrc
#

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

alias ls='ls --color=auto'
PS1='[\u@\h \W]\$ '
[ -r "$HOME/.byobu/prompt" ] && . "$HOME/.byobu/prompt"   #byobu-prompt#

# >>> conda initialize >>>
# !! Contents within this block are managed by 'conda init' !!
__conda_setup="$("$HOME/anaconda3/bin/conda" 'shell.bash' 'hook' 2> /dev/null)"
if [ $? -eq 0 ]; then
    eval "$__conda_setup"
else
    if [ -f "$HOME/anaconda3/etc/profile.d/conda.sh" ]; then
        . "$HOME/anaconda3/etc/profile.d/conda.sh"
    else
        export PATH="$HOME/anaconda3/bin:$PATH"
    fi
fi
unset __conda_setup
# <<< conda initialize <<<

alias r=~/.local/bin/radian
alias Server1="ssh andrapodon@194.56.189.204"
alias ll='ls -a'
alias Server2="ssh andrapodon@andrapodon.ch"
export PATH="$HOME/scripts:$HOME/.local/bin:$PATH"
alias ETH-VPN="sudo openconnect -u marcpe@student-net.ethz.ch --useragent=AnyConnect -g student-net sslvpn.ethz.ch"
alias r="radian"

# Quarto completion
_quarto_completions() {
    local cur="${COMP_WORDS[COMP_CWORD]}"
    local commands="render preview serve create use add update remove convert pandoc typst run list install uninstall tools publish check help"
    COMPREPLY=( $(compgen -W "${commands}" -- ${cur}) )
}
complete -o default -F _quarto_completions quarto

# OSC 52 Network Clipboard
clip() {
    local input
    if [ $# -eq 0 ]; then
        input=$(cat)
    else
        input=$(cat "$@")
    fi
    printf "\033]52;c;%s\a" "$(printf "%s" "$input" | base64 | tr -d '\n')"
}

export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion
complete -F _command swayhide

# Gemini / Antigravity Multi-Device Brain Auto-Sync
alias brain-sync="$HOME/.gemini/bin/gemini-brain-sync"
agy() {
    [ -x "$HOME/.gemini/bin/gemini-brain-sync" ] && "$HOME/.gemini/bin/gemini-brain-sync" >/dev/null 2>&1 || true
    command agy "$@"
    local rc=$?
    if [ -x "$HOME/.gemini/bin/gemini-brain-sync" ]; then
        (nohup "$HOME/.gemini/bin/gemini-brain-sync" >/dev/null 2>&1 </dev/null &)
    fi
    return $rc
}

# Human-friendly interactive conversation picker for Antigravity CLI (agy)
agy-pick() {
    local db="$HOME/.gemini/antigravity-cli/conversation_summaries.db"
    local selection uuid
    if ! command -v fzf >/dev/null 2>&1; then
        echo "Install fzf (e.g. sudo apt install fzf / sudo pacman -S fzf) for interactive search." >&2
        return 1
    fi
    [ -f "$db" ] || { echo "No conversation database found at $db" >&2; return 1; }
    selection=$(sqlite3 -separator $'\t' "$db" "
        SELECT substr(last_modified_time, 1, 10),
               CASE WHEN title != '' THEN substr(title, 1, 58) ELSE substr(preview, 1, 58) END,
               step_count || ' steps',
               conversation_id
        FROM conversation_summaries
        WHERE (title != '' OR preview != '') AND parent_conversation_id = ''
        ORDER BY last_modified_time DESC;
    " | column -t -s $'\t' | fzf --height=65% --layout=reverse --prompt="Resume agy conversation > " --preview="ls -1 $HOME/.gemini/antigravity-cli/brain/{-1} 2>/dev/null")
    [ -z "$selection" ] && return 0
    uuid=$(echo "$selection" | awk '{print $NF}')
    echo "Resuming conversation: $uuid"
    agy --conversation "$uuid" "$@"
}
