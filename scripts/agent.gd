class_name Agent
extends RefCounted
## Anything that takes up room on the road: you, a vehicle, a person, a cow. Traffic looks only at
## these when deciding what to dodge, so everyone sees everyone.

enum Kind { PLAYER, SCOOTER, CYCLE, RICKSHAW, CAR, TEMPO, TRUCK, BUS, COW, PERSON, DOG, CART, TRACTOR, HANDCART, AMBULANCE, GARBAGE, BUFFALO, PROCESSION, MAMA, TOW }

var kind := Kind.CAR
var pos := Vector2.ZERO
var vel := Vector2.ZERO
var lift := 0.0           ## how high it is: 0 on the ground, up to City.deck_top on a flyover
var dir := Vector2.RIGHT
var half_len := 19.0
var half_wid := 8.0
var body: Node2D          ## the vehicle or player, or null for people and dogs
