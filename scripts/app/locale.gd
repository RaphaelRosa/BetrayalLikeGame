## Which language the game speaks: the supported locales, the saved choice, and
## the one place [TranslationServer] is ever told anything.
##
## Plain [RefCounted] used as a namespace, exactly like [UiSkin] and
## [BoardConfig]. Not an autoload — it holds no state beyond what the engine and
## a config file already hold, and a headless harness must be able to ask it
## questions without one more singleton in the boot order.
##
## [b]The default is pt-BR, not the OS locale.[/b] The game ships to a
## Brazilian table first; a player whose Windows is in English and wants the game
## that way has the flag on the main menu, and the choice is remembered. Falling
## back to [code]OS.get_locale()[/code] would make "what language does a fresh
## install come up in" depend on the machine, which is exactly the kind of
## per-peer difference this project spends the rest of its time stamping out.
##
## [b]English text is the key.[/b] Every player-visible string is written in the
## code and the scenes in English, and [code]i18n/strings.csv[/code] maps that
## text to pt-BR. So the English column is the source of truth the code already
## contains, a missing row degrades to English rather than to a bare KEY_NAME,
## and [Control]s auto-translate their own [code]text[/code] without a
## [code]tr()[/code] at every assignment. The one rule that follows: translate
## the TEMPLATE, then format — [code]tr("%s rolls %s") % [...][/code] — because a
## formatted sentence matches no key.
class_name Locale
extends RefCounted

## Everything the game can speak, in the order the flags are shown.
const ALL: Array[StringName] = [&"pt_BR", &"en"]

## A fresh install speaks Portuguese. See the note at the top.
const DEFAULT := &"pt_BR"

## Where the choice is kept. The game's first and so far only user setting, so
## the file is named for settings in general rather than for this one.
const SETTINGS_PATH := "user://settings.cfg"
const SECTION := "locale"
const KEY := "code"

## What each flag says when hovered — in its OWN language, because the moment a
## player needs the button is the moment the interface is in a language they do
## not read.
const NAMES: Dictionary[StringName, String] = {
	&"pt_BR": "Português (Brasil)",
	&"en": "English (US)",
}


## Reads the saved choice and applies it. Called once, from [code]Flow[/code]'s
## [code]_ready()[/code] — before the first scene loads, so the main menu never
## flashes one language on its way to another.
static func apply_saved() -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH) # A missing file is a fresh install, not an error.
	var code := StringName(str(config.get_value(SECTION, KEY, String(DEFAULT))))
	if not ALL.has(code):
		code = DEFAULT
	TranslationServer.set_locale(String(code))


## Applies AND remembers. The live half is the engine's: every [Control]
## re-translates itself on the locale-changed notification, so a menu already on
## screen changes language in place.
static func set_locale(code: StringName) -> void:
	if not ALL.has(code):
		return
	TranslationServer.set_locale(String(code))
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH) # Keep whatever other sections turn up later.
	config.set_value(SECTION, KEY, String(code))
	config.save(SETTINGS_PATH)


## The locale as one of [constant ALL] — the engine may report a longer tag
## ([code]pt_BR[/code] can come back [code]pt_BR[/code] or [code]pt[/code]
## depending on what was loaded), so this is matched by prefix.
static func current() -> StringName:
	var live := TranslationServer.get_locale()
	for code in ALL:
		if live.begins_with(String(code).get_slice("_", 0)):
			return code
	return DEFAULT
