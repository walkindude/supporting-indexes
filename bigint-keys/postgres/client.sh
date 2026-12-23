# Over TCP, because the image's temporary setup server only listens on the socket.
client() { docker exec -i "$db" psql -h 127.0.0.1 -U postgres "$@"; }
ready()  { client -c 'SELECT 1' >/dev/null 2>&1; }
sql()    { client -d shop -XqAt -v ON_ERROR_STOP=1 <<<"$1"; }

# scenario "title"                     starts from an empty database
scenario() {
  echo "  $1"
  client -Xq -v ON_ERROR_STOP=1 -c 'DROP DATABASE IF EXISTS shop' -c 'CREATE DATABASE shop' 2>/dev/null || exit
}

ci_check() { client -d shop -XqAt <postgres/check.sql | grep -x '2147483648|2147483648'; }
