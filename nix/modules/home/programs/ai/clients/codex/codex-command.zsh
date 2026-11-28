_codex_in_checkout() {
  local -a original=("$@") git_paths
  local launch_dir=$PWD metadata

  while (( $# )); do
    case $1 in
      --worktree|--remote|--remote=*|-h|--help|-V|--version)
        command codex "${original[@]}"
        return
        ;;
      --) break ;;
      -C|--cd)
        launch_dir=${2-}
        (( $# > 1 )) && shift
        ;;
      -C=*|--cd=*) launch_dir=${1#*=} ;;
      -C?*) launch_dir=${1#-C} ;;
    esac
    shift
  done

  if [[ -n $launch_dir && -z ${GIT_DIR-} && -z ${GIT_COMMON_DIR-} && -z ${GIT_WORK_TREE-} ]] &&
     metadata=$(command git -C "$launch_dir" rev-parse --path-format=absolute \
       --is-inside-work-tree --absolute-git-dir --git-common-dir 2>/dev/null); then
    git_paths=("${(@f)metadata}")
    if [[ ${#git_paths} == 3 && $git_paths[1] == true && $git_paths[2] != "$git_paths[3]" ]]; then
      command codex --add-dir "$git_paths[2]" --add-dir "$git_paths[3]" "${original[@]}"
      return
    fi
  fi

  command codex "${original[@]}"
}

codex() {
  local -a original=("$@") subcommand launcher_args codex_args
  local launch_dir=$PWD arg

  case ${1-} in
    exec|e)
      if [[ ${2-} == --worktree ]]; then
        subcommand=("$1")
        shift
      fi
      ;;
  esac
  if [[ ${1-} != --worktree ]]; then
    _codex_in_checkout "$@"
    return
  fi
  shift

  if [[ ${1-} == --existing ]]; then
    launcher_args=(--existing)
    shift
  fi

  while (( $# )); do
    arg=$1
    shift
    case $arg in
      -C|--cd)
        if (( ! $# )); then
          print -u2 -- "$arg requires a directory"
          return 2
        fi
        launch_dir=$1
        shift
        ;;
      -C=*|--cd=*) launch_dir=${arg#*=} ;;
      -C?*) launch_dir=${arg#-C} ;;
      -h|--help|-V|--version)
        command codex "${original[@]}"
        return
        ;;
      --)
        codex_args+=("$arg" "$@")
        break
        ;;
      *) codex_args+=("$arg") ;;
    esac
  done

  (cd -- "$launch_dir" && codex-worktree "${launcher_args[@]}" "${subcommand[@]}" "${codex_args[@]}")
}
