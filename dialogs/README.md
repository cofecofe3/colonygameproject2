# Диалоги

Здесь лежат таймлайны Dialogic 2 (`.dtl`), персонажи (`.dch`), награды сцен (`.json`) и этот README. Версия плагина закреплена: **Dialogic 2.0-alpha-20** в `addons/dialogic/` (MIT, см. `addons/dialogic/LICENSE`); примеры из `Example Assets` с несовместимыми лицензиями удалены, встроенные звуки/шрифты VN-слоя отключены (см. `docs/architecture.md`).

Структура T-005:

- `dlg_check_demo.dtl` — демо-сцена: проверка навыка (`mechanics`, DC 12) и характеристики (`charisma`, DC 12); у каждой ветки успех/провал, в провале навыка — отдельная ветка `critical_failure` по `DialogBridge.last_outcome`;
- `dlg_check_demo.json` — награды сцены: `{ "rewards": { "<reward_id>": { "flag": "...", "flags": [...], "item": "...", "items": [...], "xp": N, "attitude": { "pastva": N } } } }`;
- `characters/*.dch` — персонажи с локализованным `display_name = "{Loc.t(\"dlg.character.<id>\")}"`.

Как писать таймлайн:

```text
char_watcher: {Loc.t("dlg.check_demo.watcher.intro")}
- {DialogBridge.check_choice("dlg.check_demo.choice.mechanics", "mechanics", 12)}
	do DialogBridge.check("mechanics", 12)
	if DialogBridge.last_success:
		char_player: {Loc.t("dlg.check_demo.skill.success")}
		do Game.apply_reward("dlg_check_demo", "skill_success")
	else:
		char_watcher: {Loc.t("dlg.check_demo.skill.failure")}
		if DialogBridge.last_outcome == "critical_failure":
			char_watcher: {Loc.t("dlg.check_demo.skill.critical_failure")}
			do Game.apply_reward("dlg_check_demo", "skill_critical_failure")
		do Game.apply_reward("dlg_check_demo", "skill_failure")
```

Правила:

- проверки навыков и характеристик — только `DialogBridge.check(primary, difficulty, secondary?, extra_modifier?)` → `Game.check(...)`; результат доступен в `DialogBridge.last_success`, `last_outcome` (`critical_failure|failure|success|critical_success`), `last_result`;
- вариант с проверкой всегда доступен и показывает тег `[Показатель значение|сложность]` (например, `[Механика 3|12]`, `[ХАР 4|12]`); текст варианта собирает `DialogBridge.check_choice("dlg.key", primary, difficulty)`;
- ветвление — по `DialogBridge.last_success`, `DialogBridge.last_outcome`, `Game.has_flag("...")`, `Game.attitude("pastva")`; провал ведёт в худшую ветку с меньшей наградой, а не в тупик;
- награды (предметы, информация/флаг, XP, отношение паствы) выдаёт только контроллер состояния: `do Game.apply_reward("<scene_id>", "<reward_id>")` по данным `<scene_id>.json`; неизвестная/битая награда или награда без изменений возвращает `false` (с предупреждением в лог для проблем с файлом);
- все реплики, варианты и имена — по ключам локализации (`dlg.*`) из `loc/ru.json`; русских литералов в `.dtl`, `.dch` и `.json` диалогов быть не должно (`tests/test_loc.gd`);
- стиль — Colony Ship / Fallout 2/3: коротко, характерно, мрачный техно-нуар; идентификаторы таймлайнов — `dlg_*`.

Запуск демо вручную: `& $env:GODOT_BIN --path .`, затем кнопка «Демо-диалог: дозорный у шкафа». Тесты моста — `tests/test_dialog_bridge.gd` и `tests/test_dialogue_rules.gd`.
