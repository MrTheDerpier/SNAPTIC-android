extends RefCounted
## Who is online, and what they say. Everybody in here is made up.

enum Kind{EXPLORER, FAN, FLOPPY, CHICKEN, COPYCAT, MARBLE, PUSHER, AFK, RUNNER}

const KIND_NAMES: Array[String] = ["Explorer", "Fan", "Floppy", "Chicken", "Copycat", "Marble", "Pusher", "AFK", "Speedrunner"]

## With spaces and signs that no real account name has.
const NAMES: Array[String] = [
	"toaster (real)", "a whole lasagna", "3 frogs", "Legal Cheese", "one (1) pea", "the floor", "HDMI 2", 
	"Sir Lag-a-lot :)", "damp towel", "error 405", "Backup Goose", "big shoe", "half a bee", "New Folder (2)", 
	"spoon (left)", "Duck Manager", "Tuesday!", "moist biscuit", "Printer Jam ~", "low battery 4%", 
	"Sofa Pilot", "Mild Salsa", "not a bot. really", "Unpaid Intern #6", "The Other Anon", "soup, but cold", 
	"Potato Mode ON", "Grandma's Wi-Fi", "a normal human", "wet sock (dry)", "Professor Bread", "Loading... 99%", 
	"bees?", "Chair Enthusiast", "Ctrl+Z", "medium pizza", "untitled.png", "Couch Gremlin!", "gravity hater <3", "Emergency Pudding", 
]

const COLORS: Array[Color] = [
	Color("ff5d5d"), Color("ff9d3b"), Color("ffd84a"), Color("9be84e"), Color("45d98a"), Color("48dfe0"), 
	Color("56aaff"), Color("8a86ff"), Color("c47bff"), Color("ff7fd0"), Color("e8c9a0"), Color("b8c4d6"), 
]

const JOINED: Array[String] = ["%s joined the game", "%s joined", "%s is here", "%s connected (ping: yes)"]
const LEFT: Array[String] = ["%s left the game", "%s timed out", "%s went to get a snack", "%s: connection lost", "%s left (mom called)"]
const KICKED: Array[String] = ["%s was kicked", "%s was kicked into the sky", "%s was kicked (reason: funny)"]

## What each kind says by itself.
const CHAT: Array[Array] = [
	["what is up there", "I bet I can climb that", "found nothing. great place", "parkour!!", "is this the way", "I have been here before I think", "who built this", "the map is so big", "trust me I know a shortcut"], 
	["wait for me", "where are we going", "best friends", "I'm right behind you", "can I come with", "team?", "you are so good at walking", "lead the way boss"], 
	["my legs", "why", "I'm ok", "help", "is this the floor", "ow", "my bones are optional", "hello from down here", "I meant to do that", "gravity 1 me 0"], 
	["go away", "nope", "NOPE", "don't look at me", "is it gone", "I'm too young to be tagged", "stay over there please", "I can see you"], 
	["wait for me", "where are we goi- I mean, hi", "stop copying me", "I did it first", "no you", "Ctrl+C", "same", "I was here first"], 
	["I am ball", "roll with it", "wheee", "no legs no problem", "round is a shape", "marble gang", "bonk"], 
	["excuse me", "coming through", "move", "beep beep", "sorry (not sorry)", "this is my hallway", "honk"], 
	["zzz", "...", "brb", "back in 5 min", "zzzzzz", "(eating)"], 
	["new route", "any% no pants", "don't distract me", "reset", "that was frame perfect", "on pace!!", "lost 0.2 there"], 
]

const POKED: Array[Array] = [
	["hi!", "want to climb something", "yo"], ["YOU POKED ME!!", "best day ever", "hi hi hi"], ["please pick me up", "not the ribs"], 
	["AAAAA", "how did you reach me"], ["hey I was about to poke you", "stop copying me"], 
	["boop", "I am ball"], ["hey, that's MY thing", "rude. I like it"], ["huh? what", "I'm awake", "5 more minutes"], ["not now!!", "there goes my run"], 
]
const BUMPED: Array[String] = ["hey", "watch it", "oof", "excuse you", "personal space", "bonk", "sorry", "I was standing there"]
const FLUNG: Array[String] = ["AAAAAAA", "wheeeee", "not again", "my sandwich", "tell my mom", "I can flyyy", "ow ow ow"]
const STOMPED: Array[String] = ["my head", "I'm not a trampoline", "squish", "do that again", "ow. nice jump though"]
const GRABBED: Array[String] = ["put me down", "wheee", "hey hey hey", "I'm flying??", "what is happening", "nice view"]
const CAUGHT: Array[String] = ["ok ok you got me", "how are you so fast", "tag. I'm out", "noooo", "I let you win"]
const CALLED: Array[String] = ["coming!!", "on my way", "omw", "wait up", "is there food", "ok"]
const SCARED: Array[String] = ["AAAAAA", "RUN", "not cool", "I'm out", "NOPE NOPE NOPE", "mommy", "who said boo"]
const JUMPED: Array[String] = ["hop", "jump!", "higher", "woo"]
const DIED: Array[String] = ["%s died", "%s didn't make it", "%s should not have gone there", "%s respawned", "%s found out what that does"]
const FELL: Array[String] = ["%s fell out of the world", "%s found the void", "%s forgot to jump", "%s took the fast way down"]
const TURTLE: Array[String] = ["F", "rip", "lol", "that looked like it hurt", "press F", "it's fine I do that all the time"]
const WAITING: Array[String] = ["are you afk?", "hello? is this thing on", "why are we standing", "good spot to stand actually", "is it lunch break"]
const BACK: Array[String] = ["I'm back", "ok back", "what did I miss"]
const FINISHED: Array[String] = ["%s!! new record", "%s. I can do better", "%s, that's a world record I think", "%s gg"]
const PUFFED: Array[String] = ["*huff puff*", "need... a break", "can't... run..."]

## The fight against the giant cursor.
const FIGHT_START: Array[String] = ["is that a CURSOR", "it's so big", "everybody get it!!", "we can take it", "who is moving the mouse", "for the desktop!!", "ok team. plan? no plan? ok"]
const FIGHT_STUCK: Array[String] = ["it's stuck!! your turn", "NOW! run into it", "bop it bop it bop it", "go go go!!", "quick, before it gets loose"]
const STRIKING: Array[String] = ["take that", "yeet", "bonk!!", "I got this", "for lasagna!!", "flying kick! (no kick)", "right click THIS", "watch me"]
const FIGHT_OUCH: Array[String] = ["ow", "I got clicked", "worth it", "it has a hitbox??", "I'm ok!!", "not the face", "lag!!", "who double clicks a person"]
const OUT: Array[String] = ["%s is out", "%s was deleted (for now)", "%s ran out of hearts", "%s has stopped working", "%s was moved to the bin"]
const FIGHT_WON: Array[String] = ["WE DID IT", "gg!!", "uninstalled!!", "you were amazing", "I helped!! a bit", "best team ever", "can we do that again"]
const FIGHT_LOST: Array[String] = ["aww", "so close", "rematch?", "it's ok we get it next time", "good try!!", "that cursor cheats"]
const FIGHTING: Array[Array] = [
	["go around it", "jump the waves!", "I found its elbow", "it's just a big arrow"], 
	["you got this!!", "I'm helping you", "hit it like before, that was cool", "best team"], 
	["I hit it with my whole body", "my legs left without me", "again!!", "wheee- ow"], 
	["NOPE", "I'm helping from over here", "AAAA it looked at me", "is it gone yet", "tell me when it's over"], 
	["I'm doing what you're doing", "same", "Ctrl+C that hit"], 
	["I am a cannonball", "rolling in", "bonk", "strike!!"], 
	["excuse me, big arrow", "beep beep", "MOVE, cursor", "this is my desktop"], 
	["zzz", "(eating)", "what's that noise", "brb"], 
	["boss any%", "this is a good split", "one more lap", "don't distract me"], 
]

## Two of them talking: the second one answers.
const TALKS: Array[Array] = [
	["does anybody know how to jump", "yes"], 
	["what's the wifi password", "it's password"], 
	["is this game multiplayer", "no"], 
	["who turned off gravity", "nobody it's just tuesday"], 
	["trade?", "I have 1 pebble"], 
	["ping check", "pong"], 
	["what are we looking for", "I thought YOU knew"], 
	["how do I get out of the marble", "you don't"], 
	["anybody want to race", "I already won"], 
	["first", "second"], 
	["is that guy ok", "which one"], 
	["I think I'm lost", "that's the main quest"], 
	["my cat is on the keyboard", "tell the cat gg"], 
	["is water wet", "server rules say no"], 
	["am I the only real person here", "yes"], 
	["nice legs", "thanks they came with the model"], 
]


static func pick(lines: Array) -> String:
	return str(lines.pick_random()) if not lines.is_empty() else ""
