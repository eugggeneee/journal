# Одно актуальное полное издание beta.27

Исходный 95-страничный атлас не менять. Нативная область текущего релиза
определяется точным SHA-связанным capture manifest: 19 страниц,
1 196 кадров приложения и 2 648 виджетов. Исторические 76 страниц не входят
в новый файл. Отложенное дополнение должно подтвердить ещё 1 864 кадра
приложения и 3 044 виджета, плюс 176 и 498 точных ссылок на оригиналы.
Всего 8 752 нативных растровых кадров и 674 ссылки на присутствующие в том же
документе оригиналы. Ссылки не создают вторые копии PNG.

После успешной нативной съёмки всех shard/device и проверки точного live plan,
используйте тот же закреплённый checkout источника, recipe и базовый LFS checkout,
что и у прежнего missing-only supplement:

```sh
python3 scripts/project/penpot_motif_supplement.py consolidate PLAN.json \
  --raw RAW --app APP --recipe RECIPE --base-root BASE --out SINGLE
python3 scripts/project/penpot_motif_supplement.py verify-consolidated PLAN.json \
  --raw RAW --app APP --recipe RECIPE --base-root BASE --out SINGLE
```

Команда не публикует ничего, не создаёт постоянные companion-документы.
Две нативные проверки исходных app/widget данных выполняются полностью.
Сборка сохраняет все актуальные графы страниц и geometry, сверяет каждый
PNG SHA-256, CRC и фактические размеры, дедуплицирует объекты только по точным
байтам (SHA-256), отклоняет коллизии UUID, неполное покрытие и неизвестные
записи. В результате в SINGLE находятся только current.penpot и captures.json.
Вторая команда повторно получает live evidence, строит свежий независимый
файл и сверяет оба результата побайтно через SHA-256/размер и точный manifest.
Для двух независимых сборок нужны достаточное место и время.

Если полная сборка достигает 2 GiB, операция завершается без результата.
Нельзя обойти лимит потерей качества, скрытым пропуском изображений,
искусственным рисунком, двумя постоянными full-файлами или как будто успешной
частичной публикацией. До действительной сборки неизвестен точный размер.

Обычная команда индекса продолжает отклонять неидентичную замену одного тега.
Единоразовая миграция beta.27 имеет отдельную проверку и не разрешает общий same-tag update.

Специальный read-only workflow `variations-beta27-current.yml` закрепляет
capture 52365410311, Android recovery 52375360761, iOS recovery 52461561697,
iPad recovery 52461624642 и базу 6a636f97d2305c1b9799ad89fc172f418b569481.
Он экспортирует один временный handoff ZIP только после полного независимого
native replay. До terminal success всех входов запуск не считается доказательством.
После owner-публикации точного content-addressed asset и проверки публичной
доступности, примените:

```sh
python3 scripts/project/penpot_index.py replace-consolidated-beta27 CANDIDATE.json \
  --expected-index-sha256 CURRENT_INDEX_SHA256 --run EXACT_SUCCESSFUL_RUN \
  --handoff-zip HANDOFF.zip
```

Команда принимает только одноразовый переход исходного текущего beta.27
LFS-указателя на новый media asset того же релиза, проверяет owner, полный ZIP,
успешный main workflow, точные нативные receipt IDs, SHA текущих original pages
и frames, а также signed-out readback. Только после успеха подготовьте в одном
owner commit новый index/proof и удаление старых текущих LFS path/captures/release
manifest + точное прежнее правило LFS. Старый Git/LFS объект/историю не удалять.
