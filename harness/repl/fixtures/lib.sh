# Helpers of the shell scene. Sourced into the session with repl-load-system.

greet() {
  echo "hello, $1"
}

backup_name() {
  # backup_name FILE: the name of FILE's backup copy
  local file=$1
  echo "${file%.*}.bak"
}

count_lines() {
  local total=0 file
  for file in "$@"; do
    total=$((total + $(wc -l < "$file")))
  done
  echo "$total"
}
