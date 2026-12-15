class_name Fighter
extends Node
## Stan walczącego: krew, siły, rany i pancerz w strefach ciała.
## Węzeł-dziecko postaci (CharacterBody3D), obok węzła "Model" z character.gd.
##
## Model obrażeń (uproszczony, ale oparty na realiach):
## - trafienie wybiera strefę ciała, a każda strefa ma swój pancerz,
## - pancerz inaczej znosi pchnięcie, cięcie i uderzenie obuchem,
## - grot, który nie przebije płyt, zostawia tylko stłuczenie (koszt sił),
## - przebicie zostawia ranę, a rana krwawi, aż ktoś ją opatrzy,
## - rana nogi spowalnia, rana ręki osłabia pchnięcie.

signal hit_landed(target: Fighter, report: String)
signal wounded(report: String)
signal died
signal note(text: String)
signal armor_tested(armor: String)

const MAX_BLOOD := 100.0
const MAX_STAMINA := 100.0
const ATTACK_COST := 22.0
const RUN_COST := 7.0  # na sekundę
const STAMINA_REGEN := 14.0
const REACH := 2.6  # sulica: drzewce ok. 2,2 m plus wypad
const ARC_DEG := 40.0
const IMPACT_TIME := 0.43  # moment pełnego wypadu w animacji pchnięcia

## Strefy ciała: [nazwa w mianowniku, szansa trafienia, nazwa w miejscowniku]
const ZONES := {
	"head": ["głowa", 0.12, "w głowę"],
	"torso": ["tułów", 0.48, "w tułów"],
	"arm": ["ramię", 0.18, "w ramię"],
	"leg": ["noga", 0.22, "w nogę"],
}

## Pancerz: ile obrażeń zatrzymuje (0..1) wobec [pchnięcia, cięcia, obucha]
const ARMOR := {
	"brygantyna": [0.85, 0.92, 0.35],
	"przeszywanica": [0.35, 0.55, 0.25],
	"kapalin": [0.8, 0.9, 0.4],
	"salada": [0.85, 0.9, 0.45],
	"nogawice": [0.0, 0.05, 0.0],
}

## formy w bierniku do relacji ("przebijając brygantynę")
const ARMOR_ACC := {
	"brygantyna": "brygantynę", "przeszywanica": "przeszywanicę", "kapalin": "kapalin",
	"salada": "saladę", "nogawice": "nogawice",
}

@export var display_name := "Zaciężny"
## nazwa w bierniku ("ranisz najemnika zakonu"); dla gracza puste
@export var name_acc := ""
@export var helmet := "kapalin"
@export var base_damage := 34.0

var blood := MAX_BLOOD
var stamina := MAX_STAMINA
var wounds: Array[Dictionary] = []  # {zone, kind, bleed}
var dead := false
var running := false
var bandages := 3
var bandaging := 0.0  # sekundy do końca opatrywania
var _cooldown := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	add_to_group("fighters")


func body() -> CharacterBody3D:
	return get_parent() as CharacterBody3D


func model() -> Node3D:
	return get_parent().get_node("Model") as Node3D


func armor_for(zone: String) -> String:
	match zone:
		"head":
			return helmet
		"torso":
			return "brygantyna"
		"arm":
			return "przeszywanica"
	return "nogawice"


func bleeding() -> float:
	var b := 0.0
	for w in wounds:
		b += w.bleed
	return b


## mnożnik prędkości: rany nóg i zmęczenie
func speed_factor() -> float:
	var f := 1.0
	for w in wounds:
		if w.zone == "leg":
			f *= 0.7
	if stamina < 10.0:
		f *= 0.75
	return f


func can_run() -> bool:
	return stamina > 5.0 and not _has_wound("leg", 2)


func _has_wound(zone: String, count := 1) -> bool:
	var n := 0
	for w in wounds:
		if w.zone == zone:
			n += 1
	return n >= count


func _process(delta: float) -> void:
	if dead:
		return
	_cooldown = max(0.0, _cooldown - delta)
	if running:
		stamina = max(0.0, stamina - RUN_COST * delta)
	elif _cooldown <= 0.0:
		# utrata krwi spowalnia odzyskiwanie sił
		stamina = min(MAX_STAMINA, stamina + STAMINA_REGEN * delta * (0.4 + 0.6 * blood / MAX_BLOOD))
	if bandaging > 0.0:
		bandaging -= delta
		if bandaging <= 0.0:
			for w in wounds:
				w.bleed *= 0.1
			note.emit("%s: rany opatrzone płótnem, krwawienie prawie ustało." % display_name)
	var b := bleeding()
	if b > 0.0:
		blood -= b * delta
		if blood <= 0.0:
			_die()


func start_bandage() -> bool:
	if dead or bandages <= 0 or bandaging > 0.0 or bleeding() < 0.05:
		return false
	bandages -= 1
	bandaging = 4.0
	note.emit("%s opatruje rany." % display_name)
	return true


func is_busy() -> bool:
	return dead or bandaging > 0.0 or _cooldown > 0.0


## Pchnięcie: zwraca false, gdy brak sił albo trwa poprzedni cios.
func try_attack() -> bool:
	if dead or bandaging > 0.0 or _cooldown > 0.0 or stamina < ATTACK_COST * 0.5:
		return false
	# zmęczony walczący pcha słabiej
	var power := clampf(stamina / ATTACK_COST, 0.5, 1.0)
	stamina = max(0.0, stamina - ATTACK_COST)
	_cooldown = 1.1
	model().call("attack")
	await get_tree().create_timer(IMPACT_TIME).timeout
	if dead:
		return true
	var target := _find_target()
	if target:
		var report := target.take_hit(self, "pchnięcie", base_damage * power * (0.65 if _has_wound("arm") else 1.0))
		hit_landed.emit(target, report)
	return true


func _find_target() -> Fighter:
	var me := body().global_position
	var facing := model().global_basis.z
	facing.y = 0.0
	facing = facing.normalized()
	var best: Fighter = null
	var best_d := REACH
	for f in get_tree().get_nodes_in_group("fighters"):
		var other := f as Fighter
		if other == self or other.dead:
			continue
		var to := other.body().global_position - me
		to.y = 0.0
		var d := to.length()
		if d > best_d or d < 0.01:
			continue
		if rad_to_deg(facing.angle_to(to / d)) > ARC_DEG:
			continue
		best = other
		best_d = d
	return best


func _pick_zone() -> String:
	var r := _rng.randf()
	for z in ZONES:
		r -= ZONES[z][1]
		if r <= 0.0:
			return z
	return "torso"


## Przyjmuje cios i zwraca krótką relację do dziennika walki.
func take_hit(attacker: Fighter, kind: String, damage: float) -> String:
	if dead:
		return ""
	var zone := _pick_zone()
	var armor := armor_for(zone)
	var idx := ["pchnięcie", "cięcie", "obuch"].find(kind)
	var stop: float = ARMOR[armor][idx]
	# grot czasem trafi w szczelinę między płytkami albo pod rondo hełmu
	var gap := _rng.randf() < 0.18
	if gap:
		stop *= 0.3
	var through := damage * (1.0 - stop) * _rng.randf_range(0.8, 1.2)
	armor_tested.emit(armor)
	# podmiot i dopełnienie relacji: "Ranisz najemnika", "Najemnik rani cię"
	var you_hit := attacker.name_acc == ""
	var whom := name_acc if name_acc != "" else "cię"
	var where: String = ZONES[zone][2]
	model().call("flinch")
	if through < 6.0:
		# pancerz zatrzymał grot: tylko stłuczenie i utrata tchu
		stamina = max(0.0, stamina - damage * 0.35)
		blood -= damage * 0.04
		var stopv := "zatrzymują" if armor == "nogawice" else "zatrzymuje"
		var msg := ("Trafiasz %s %s, ale %s %s grot." % [whom, where, armor, stopv]) if you_hit \
			else ("%s trafia %s %s, ale %s %s grot." % [attacker.display_name, whom, where, armor, stopv])
		if blood <= 0.0:
			_die()
		return msg
	blood -= through * 0.45
	var bleed := through * 0.06 * (1.6 if zone == "torso" else 1.0)
	wounds.append({"zone": zone, "kind": "kłuta", "bleed": bleed})
	var how := "przez szczelinę w pancerzu" if gap else "przebijając %s" % ARMOR_ACC[armor]
	var verb := ("Ranisz %s" % whom) if you_hit else ("%s rani %s" % [attacker.display_name, whom])
	var msg := "%s %s, %s. Rana kłuta krwawi." % [verb, where, how]
	if zone == "head" and through > 22.0:
		blood = 0.0
		msg = "%s %s, %s. Cios śmiertelny." % [verb, where, how]
	wounded.emit(msg)
	if blood <= 0.0:
		_die()
	return msg


func _die() -> void:
	if dead:
		return
	dead = true
	blood = 0.0
	model().call("die")
	died.emit()


## Krótki opis ran do interfejsu
func wounds_text() -> String:
	if wounds.is_empty():
		return "bez ran"
	var parts := []
	for w in wounds:
		var state := "krwawi" if w.bleed > 0.3 else "opatrzona"
		parts.append("%s: rana %s, %s" % [ZONES[w.zone][0], w.kind, state])
	return "\n".join(parts)
