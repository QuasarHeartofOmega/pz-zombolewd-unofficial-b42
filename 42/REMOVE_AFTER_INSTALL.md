# ВАЖНО: удалите эти файлы вручную после распаковки патча

Патч-архив только добавляет и заменяет файлы — удалять он не умеет.
После распаковки поверх оригинала ОБЯЗАТЕЛЬНО удалите:

- 42/media/lua/client/ZomboLewdDebug.lua
- 42/media/lua/server/ZomboLewd/ZomboLewdServerModOptions.lua
- 42/media/AnimSets/player/actions/__AnimSetTemplate.xml

ВНИМАНИЕ: если не удалить ZomboLewdServerModOptions.lua, ВЫДЕЛЕННЫЙ СЕРВЕР
УПАДЁТ ПРИ СТАРТЕ. Это не баг патча — патч удаляет этот файл в репозитории,
но архив не может удалить его в вашей папке мода.
