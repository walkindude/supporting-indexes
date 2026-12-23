# Over TCP, because the image's temporary setup server has networking switched off.
client() { docker exec -i "$db" mysql -h 127.0.0.1 "$@"; }
ready()  { client -e 'SELECT 1' >/dev/null 2>&1; }
sql()    { client -N shop <<<"$1"; }

# scenario "title" [strict|lax]        starts from an empty database
scenario() {
  local mode=DEFAULT; [ "${2:-strict}" = strict ] || mode="''"
  echo "  $1"
  client -e "SET GLOBAL sql_mode = $mode; DROP DATABASE IF EXISTS shop; CREATE DATABASE shop" || exit
}

ci_check() { client -N shop <mysql/check.sql | grep -x $'2147483648\t2147483648'; }
