-- TALOS, Act 3: Barris Alone. Barris point of view.
-- Same data format as act1.lua. Flags and counters carry over from Acts 1 and 2.
-- Counters: air is reused again. hud "hours" = HOURS n (the silent shift), hud "air" = AIR n (suit, hull sweep),
--           hud "seal" = SEAL n (Parker locking down the ship).
-- Flags set here: kept_copy, purged_tape, tapped_back, told_parker, ignored_knock, went_out, stayed_in, backed_off,
--                 ran_to_figure, out_late, kept_talking, told_promise, reminded_vow, ran_to_deck, wavered, listened_end,
--                 breath_test, refused_voice, said_dust, named_self, held_name.
-- kept_copy (you kept Rey's tape) is what unlocks the last ending in Act 4.

return {
  act_name = "Act three: Barris Alone",
  clues = {
    c_promise  = "I promised her I would come home. The vent finished the sentence for me.",
    c_rey_tape = "Rey's recovered tape: 'it's already inside us', and under it a second voice: 'we are already breathing for it'.",
    c_dont     = "The tape ended on a line none of us would say: 'don't wake the dust'.",
    c_tapback  = "I knocked back, three and two. The hull answered with the pattern turned inside out.",
    c_figure   = "Something waved at me from the plain. It got closer when I looked away and carried no ID tag.",
    c_chime    = "Parker heard the Drecess launch chime inside the ship. Three notes. Even dream recall is corporate property.",
    c_stable   = "After Parker went every screen said STABLE. I switched them off. They came back on.",
    c_richer   = "The oxygen is richer and I feel lighter. The sensors perform normal for me.",
    c_frost    = "The dust in the vent draws frost lines, like a map of branching nerves.",
    c_breath   = "When I breathe out the dust trembles. When I breathe in it settles. It follows me.",
    c_map      = "Out on the plain the dust has drawn a schematic. A neural map. It is looking back.",
    c_voices   = "Gray, Johnson and Parker on the comms, each a half beat out of phase with the others.",
  },

  scenes = {

    ---------------------------------------------------------------- THE SILENT SHIFT
    b_start = {
      place = "BARRIS ALONE",
      hud = "hours",
      enter = { air_set = 2 },
      text = {
        "CREW STATUS REPORT. Three confirmed deceased. One missing command module.",
        "You have started keeping count because counting is easier than remembering names. Names have faces, and faces lead to her: the woman in the kitchen light, her thumb tracing the small scar on your wrist.",
        "'Promise me you'll come back.'",
        "You always promise. Even now, in the hollow quiet of the ship, you catch yourself mouthing the words. The dust in the vents whispers the rest for you.",
        { "Parker works beside you. Neither of you speaks. It is something you are doing together.", when = "trust>=3" },
        { "Parker works beside you, a careful arm's length away.", when = "trust<=1" },
        { "You notice you are breathing in time with the vents. You stop. You start again.", when = "sync>=5" },
      },
      next = "b_hub", cont = "Begin the shift",
    },

    b_hub = {
      place = "THE SILENT SHIFT",
      hud = "hours",
      text = {
        { "Shift cycle: active. Nutrient dispersal: complete. Crew quota: satisfied. The ship keeps its schedule for a crew that is now two people wide.", when = "!r_b_hub" },
        { "The ship keeps its schedule. You have run out of things to do that are not sleeping.", when = "r_b_hub & air<1" },
        { "The ship keeps its schedule.", when = "r_b_hub & air>=1" },
      },
      choices = {
        { "Run the oxygen checks with Parker", to = "b_checks", when = { "!v_b_checks", "air>=1" }, air = -1 },
        { "Open the audio recovered from the command module", to = "b_audio", when = { "!v_b_audio", "air>=1" }, air = -1 },
        { "Let yourself think about home", to = "b_home", when = { "!v_b_home", "air>=1" }, air = -1 },
        { "Try to sleep", to = "b_night" },
      },
    },

    b_checks = {
      place = "THE SILENT SHIFT",
      hud = "hours",
      text = {
        "Parker's hands move through the ritual: check the oxygen levels, adjust the temperature, confirm the hydrocycle timer. She moves with the mechanical grace of habit, not because she cares but because stopping would make the silence louder.",
        "Somewhere in the hull a motor clicks and starts its next task, like a heartbeat trying to remember its rhythm.",
        "'It keeps running,' you mutter. 'Doesn't even notice we're gone.'",
        "She doesn't answer. Her hands hover over the keys, trembling a little, then carry on.",
      },
      choices = {
        { "Say something to her", to = "b_checks_say" },
        { "Let the silence stand", to = "b_checks_quiet" },
      },
    },

    b_checks_say = {
      place = "THE SILENT SHIFT",
      hud = "hours",
      enter = { trust = 1 },
      text = {
        "'We're still here,' you say. 'Both of us.'",
        "She doesn't look up. But her hands stop shaking for the length of one confirmation beep, and that is more than you were expecting.",
      },
      next = "b_hub", cont = "Back to the shift",
    },

    b_checks_quiet = {
      place = "THE SILENT SHIFT",
      hud = "hours",
      enter = { sync = 1 },
      text = {
        "You let the hum fill it. It does, easily, almost gratefully. Confirmation tones, a fan changing pitch, the soft tick of a valve.",
        "By the end of the hour you could not say which of the sounds were the ship's and which were Parker's breathing.",
      },
      next = "b_hub", cont = "Back to the shift",
    },

    b_audio = {
      place = "RECOVERED AUDIO",
      hud = "hours",
      enter = { clue = "c_rey_tape" },
      text = {
        "The diagnostics console flickers. 'Recovered something from the command module,' you say. 'Partial audio logs. Rey's ID tag.'",
        "'Play it,' says Parker.",
        "Static laced with mechanical distortion. A man's voice, faint and uneven, like a transmission trapped inside the walls.",
        "'...containment breach... not mechanical... it moves through...'",
        "'...don't come down here... it's already inside us...'",
        "You scrub backward and raise the gain. Under Rey there is another voice, human syllables folded over one another, each half a second out of phase. One line repeats, buried deep in the noise: 'we are already breathing for it.'",
        "FILE INTEGRITY COMPROMISED. SOURCE CORRUPT.",
        "'It's just feedback,' you say. The speaker clicks, too deliberate to be static. A man's voice, closer: '...don't wake the dust...'",
        { "The file header gives the channel: the command module's own, fifty-two minutes after separation. Danes told you Rey was gone. Somebody wearing his tag spoke from inside her ship.", when = "clue_hatch_figure" },
        "The channel goes dead. Parker stares at the console. 'Archive it,' she says quietly. When you don't move: 'Now. Before it plays again.'",
      },
      enter_if = { { when = "!clue_c_dont", clue = "c_dont" } },
      choices = {
        { "Purge it, as she says", to = "b_audio_purge" },
        { "Say you will. Keep a copy.", to = "b_audio_keep" },
      },
    },

    b_audio_purge = {
      place = "RECOVERED AUDIO",
      hud = "hours",
      enter = { set = { "purged_tape" }, trust = 1 },
      text = {
        "You purge it. The deletion tone chimes, three notes, gentle as breath.",
        "Parker lets out a breath you did not know she was holding. 'Thank you,' she says, to the console.",
        "You did what was asked. You are not sure that was the same as doing what was right.",
      },
      next = "b_hub", cont = "Back to the shift",
    },

    b_audio_keep = {
      place = "RECOVERED AUDIO",
      hud = "hours",
      enter = { set = { "kept_copy" }, trust = -1 },
      text = {
        "Your thumb finds the key on your wrist terminal. A copy slides onto its local drive, one tiny blip, while the other hand purges the file. The deletion tone chimes, three notes, gentle as breath.",
        "Parker does not look up. That is how you know she saw the file count.",
        "She says nothing. The silence is a different shape afterwards.",
      },
      next = "b_hub", cont = "Back to the shift",
    },

    b_home = {
      place = "THE SILENT SHIFT",
      hud = "hours",
      enter = { sync = 1, clue = "c_promise" },
      text = {
        "Steam off a mug. Yellow through the blinds. A fridge humming in a room you will not see again.",
        "She traces the scar on your wrist and says it the way she always said it: 'Promise me you'll come back.'",
        "This time you say it out loud, in the empty bay, just for the sound. 'I promise I'll come home.'",
        "The vent beside you says it a half beat later, in your voice, and then adds something you didn't: 'We know.'",
      },
      next = "b_hub", cont = "Back to the shift",
    },

    ---------------------------------------------------------------- THE KNOCKING
    b_night = {
      place = "NIGHT",
      text = {
        "Sleep won't come. You lie on your bunk counting the pulse of the air recyclers until the numbers blur. The hum of the ship has become too familiar, steady, almost gentle, until something new creeps in beneath it.",
        "A faint tapping. Irregular at first, then deliberate. Three beats. Pause. Two beats. Pause. Almost like code.",
        "It seems to come from under the deck, deep in the service channels. Too soft to be machinery, too precise to be random.",
        "A quick diagnostic from your wrist terminal: NO MECHANICAL FAULT DETECTED. AUDIO SIGNATURE: UNKNOWN ORGANIC IRREGULARITY.",
        "'Great,' you mutter.",
      },
      next = "b_knock", cont = "Listen",
    },

    b_knock = {
      place = "NIGHT",
      text = {
        "Parker's voice drifts from the command deck, thin with fatigue. 'It's resonance. The ship's belly is full of dust. You're hearing it settle.'",
        "You want to believe her, but the word full sticks in your mind like grit in a wound.",
        "Then, in the dark, a voice that has her patience and not her pitch: 'You're tired, Leo. You always work too long.'",
        "The vents sigh in rhythm with the words. 'You're not here,' you whisper. A single knock answers from the outer hull, far away, like someone tapping from the void.",
      },
      choices = {
        { "Knock back: three, pause, two", to = "b_tapback" },
        { "Call Parker and tell her you heard it too", to = "b_tell" },
        { "Pull the pillow over your head", to = "b_pillow" },
      },
    },

    b_tapback = {
      place = "NIGHT",
      enter = { set = { "tapped_back" }, sync = 2, clue = "c_tapback" },
      text = {
        "You rap your knuckles on the bulkhead. Three, pause, two.",
        "The pause that follows is the longest you have ever sat through. Then the answer comes, the same count, with the pattern turned inside out: two, pause, three. Like a name written backwards.",
        "You lie there with your hand against the metal. It is warm.",
      },
      next = "b_console", cont = "An hour later",
    },

    b_tell = {
      place = "NIGHT",
      enter = { set = { "told_parker" }, trust = 1 },
      text = {
        "'I hear it too,' you say over the comm. 'I'm not going mad. Say you hear it.'",
        "A long pause. 'I hear something,' says Parker. Not resonance. Not reassurance. Just the truth, which from her is a gift. 'Stay on the line a minute.'",
        "Neither of you says anything. The tapping goes on beneath you both.",
      },
      next = "b_console", cont = "An hour later",
    },

    b_pillow = {
      place = "NIGHT",
      enter = { set = { "ignored_knock" } },
      text = {
        "The tapping follows you anyway, through the bulkhead, through the pillow, light as breath against your ear.",
        "When you close your eyes you can almost hear it forming words, slow, patient, older than language. A code you don't know but somehow understand.",
      },
      next = "b_console", cont = "An hour later",
    },

    b_console = {
      place = "DIAGNOSTICS",
      text = {
        "The knocking returns an hour later, soft but insistent. You sit at the diagnostics console, every light steady, every system reading clean. Three taps, a pause, then two more. You stare at the bulkhead as if the pattern itself were breathing.",
        "You try to work: pressure checks, thermal output. Anything to drown it out. But the rhythm has lodged in your skull. When it comes a third time, faint and far away, you stand.",
      },
      choices = {
        { "Suit up and sweep the hull", to = "b_suit" },
        { "Log it and stay inside", to = "b_stay" },
      },
    },

    b_stay = {
      place = "THE VIEWPORT",
      enter = { set = { "stayed_in" }, sync = 1, clue = "c_figure" },
      text = {
        "You log it. 'Acoustic anomaly, unidentified, hull.' Your voice sounds like someone else's reading a manual.",
        "You take the knocking to the viewport instead and watch the plain, and the plain, after a while, watches back. A smear of movement on the horizon, too far to see. Unmistakably human.",
        "It raises an arm. Slowly. Deliberately. Waving.",
        "You watch it wave until your eyes ache. When you blink, it is gone, and the glass in front of your face has fogged on the outside.",
      },
      next = "b_parker_call", cont = "The comm light blinks",
    },

    ---------------------------------------------------------------- THE HULL SWEEP
    b_suit = {
      place = "PREP BAY",
      hud = "air",
      enter = { set = { "went_out" }, air_set = 4 },
      text = {
        "'Parker, I'm doing a hull sweep.' A pause, then her tired reply: 'At this hour?' 'Just want to make sure nothing's working loose.' She doesn't argue. 'Be quick.'",
        "You move through the prep bay by muscle memory, sealing the suit in stages. Each clasp sounds too loud. Helmet on. Oxygen feed steady. Visor down.",
        "The airlock cycles open with a hiss like a sigh. Beyond it lies the surface of Talos: a flat, endless plain of pale dust, light burning white and depthless. No sound. No wind. Only your heartbeat in the helmet.",
        "You have four breaths of margin in your reserve, give or take. Spend them well.",
      },
      next = "b_plain", cont = "Step down",
    },

    b_plain = {
      place = "THE PLAIN",
      hud = "air",
      text = {
        "The first thing you notice is how soft the dust is, how it swallows the shape of your boots and refuses to give them back. The second is the way it shimmers, faint motes rising and falling like something exhaling through the planet's skin.",
        "The knock comes again. This time from the open plain.",
      },
      choices = {
        { "Walk the hull perimeter and scan for damage", to = "b_perimeter", when = { "!v_b_perimeter", "air>=2" }, air = -2 },
        { "Turn toward the knocking", to = "b_figure" },
      },
    },

    b_perimeter = {
      place = "THE HULL",
      hud = "air",
      text = {
        "You walk the perimeter scanning for damage. Nothing but fine particulate scratches glittering under the work-light. You tell yourself to log the pattern and turn back.",
        "The scratches aren't random. Look at them from the right angle and they branch, the way frost branches on glass. You stop looking at them from the right angle.",
      },
      next = "b_plain", cont = "Turn from the hull",
    },

    b_figure = {
      place = "THE PLAIN",
      hud = "air",
      text = {
        "You turn toward the sound. A figure stands on the horizon. Too far to see clearly, a smear of movement in the glare, but unmistakably human. It raises an arm. Slowly. Deliberately.",
        "Waving.",
        { "A suited figure. Black, reflective visor. You have heard this exact silhouette described, tapping at a hatch.", when = "clue_hatch_figure" },
        "'Captain?' Your voice cracks inside the helmet. 'Danes, is that you?' Static fills the channel, dry and whispering. The figure waves again.",
      },
      enter = { clue = "c_figure" },
      choices = {
        { "Run toward it", to = "b_run", when = "air>=2", air = -2 },
        { "Hail it again on comms", to = "b_hail" },
        { "Back away, eyes on it", to = "b_back_off" },
      },
    },

    b_run = {
      place = "THE PLAIN",
      hud = "air",
      enter = { set = { "ran_to_figure" }, sync = 1 },
      text = {
        "You start to run. Five, maybe six paces before the rational part of your brain screams equipment, distance, oxygen.",
        "You stop, chest heaving, torn between the rules that keep you alive and the voice that says she might still be out there.",
      },
      next = "b_close", cont = "Look up",
    },

    b_hail = {
      place = "THE PLAIN",
      hud = "air",
      text = {
        "'Danes, answer me. Danes.' The channel breathes. That is the only word for it. A slow exhale of static and then, a beat later, the same breath again.",
        "It isn't a reply. It's a rehearsal of one.",
      },
      next = "b_close", cont = "Look up",
    },

    b_back_off = {
      place = "THE PLAIN",
      hud = "air",
      enter = { set = { "backed_off" } },
      text = {
        "You back toward the hull one step at a time, eyes fixed on the horizon. The rules that keep you alive are loud in your ear. The voice that says she might still be out there is louder, and you hate that it is.",
      },
      next = "b_close", cont = "Look again",
    },

    b_close = {
      place = "THE PLAIN",
      hud = "air",
      text = {
        "When you look again the figure is closer, impossibly closer, just a dozen metres away, standing perfectly still. It is facing you now, arm lowered, head slightly tilted. No signal. No ID tag on your scanner.",
        "Then, with a shimmer of heat haze, it blinks out like a reflection wiped from glass.",
      },
      choices = {
        { "Stand and watch the place it was", to = "b_stare", when = "air>=1", air = -1 },
        { "Go back inside", to = "b_airlock" },
      },
    },

    b_stare = {
      place = "THE PLAIN",
      hud = "air",
      enter = { sync = 1 },
      text = {
        "You stand there a long time, staring at the place it was. The dust there is smooth, unmarked, as if nothing has ever stood on it. Then it stirs, and the smoothness folds into a shallow print the exact size of your own boot.",
        "Your suit alarm chimes. O2 reserve falling.",
      },
      next = "b_airlock", cont = "Go inside",
    },

    b_airlock = {
      place = "AIRLOCK",
      enter_if = { { when = "air<=1", set = { "out_late" } } },
      text = {
        "You seal the airlock and slide down the wall, helmet still on, pulse hammering in your throat. The tapping has stopped.",
        { "Your reserve was in the red the whole way back. You'll feel that later.", when = "air<=1" },
        "When you finally take the helmet off you swear you can still hear breathing, slow and steady, from somewhere deep beneath the floor.",
      },
      next = "b_parker_call", cont = "The comm light blinks",
    },

    ---------------------------------------------------------------- PARKER'S CALL
    b_parker_call = {
      place = "THE CALL",
      hud = "seal",
      enter = { air_set = 3 },
      text = {
        "The comm light blinks. Parker's ID. Relief breaks across you before you can think.",
        "'Parker. You're up late.'",
        "Her voice comes through ragged, layered, one signal trailing the other by half a second, as if an echo had learned to talk.",
        "'Movement in the ducts,' she says. 'Feels like breathing.'",
        "'Where are you?' 'Command deck. It's faint. Might just be air pressure.' 'Run a local sweep anyway.' 'I did.' A pause, brittle. 'It's not pressure.'",
        "A laugh, thin and joyless. 'There's nothing alive out there, Barris. Except us.'",
        "'Then what is it?' 'Maybe resonance,' she says, in your own measured tone. 'Maybe the ship really is full of dust.'",
        "The silence stretches. You realise you are gripping the console until your knuckles blanch.",
      },
      choices = {
        { "'Talk to me, Parker. Just keep talking.'", to = "b_call2", set = { "kept_talking" }, trust = 1, air = -1 },
        { "'Where exactly are you standing?'", to = "b_call2", air = -1 },
        { "'Stay where you are. I'm coming.'", to = "b_gone", set = { "ran_to_deck" }, air = -1 },
      },
    },

    b_call2 = {
      place = "THE CALL",
      hud = "seal",
      text = {
        "She takes a shaky breath. 'You ever think about what's left of us back home? Do you wonder if they're thinking of us?'",
        "'Don't do that.' 'I can't help it. Sometimes I think I can hear them. The ones we left behind. Just under the static.'",
        "The echo in her voice doubles again, two Parkers speaking out of sync.",
        "'Your mic's glitching,' you say.",
        "'No,' both voices reply. 'It's not.'",
      },
      choices = {
        { "Tell her about the kitchen, the scar, the promise", to = "b_call3", set = { "told_promise" }, trust = 1, sync = 1, air = -1, when = "v_b_home" },
        { "'Don't do that. Stay with me.'", to = "b_call3", air = -1 },
        { "Ask about the alert tone on the line", to = "b_chime", air = -1 },
      },
    },

    b_chime = {
      place = "THE CALL",
      hud = "seal",
      enter = { clue = "c_chime" },
      text = {
        "'The alert,' she says. 'Three rising notes. You hear it?' You do. 'It's the Drecess launch chime, Barris. The same pitch as every briefing, every contract signature. The sound of obedience.'",
        "'I was back in the boardroom just now. The man with the silver badge. We make the impossible habitable. He said the emotional telemetry, even dream recall, would be corporate property. Pure research value.'",
        "'Maybe they have. Maybe that's what the thing in the vents is doing. Building a world out of what's left of us.'",
        "It is the longest thing she has said in days. You don't know whether to be glad.",
      },
      next = "b_call3", cont = "Stay on the line",
    },

    b_call3 = {
      place = "THE CALL",
      hud = "seal",
      text = {
        "An alert tone slices through your headset, three rising notes.",
        "'Pressure flux?' you ask. 'I already fixed it,' she murmurs. 'Locked everything down.' 'Parker, what did you do?'",
        "'I think it's inside the walls now.' Then, softer: 'You don't understand. It's perfect. No leaks. No noise. It's how it should have been.'",
        "Her breath fills the channel, ragged, uneven. 'Maybe that's all we were ever meant to do,' she whispers. 'Stop touching it.'",
      },
      choices = {
        { "'Parker. Come away from the ducts. Come and talk to me.'", to = "b_end_a", air = -1 },
        { "'Nobody died tonight. You said you'd seal the ship if anyone else died.'", to = "b_end_b", air = -1 },
        { "Say nothing. Listen.", to = "b_end_c", air = -1 },
      },
    },

    b_end_a = {
      place = "THE CALL",
      hud = "seal",
      enter_if = { { when = "trust>=3", set = { "wavered" }, trust = 1 } },
      text = {
        "'Come away from the ducts,' you say. 'Come away and talk to me. Please.'",
        { "There is a pause. Not hers. Long enough that you think she heard. When her voice comes back it is only her own, one voice, small and tired: 'Leo...'", when = "wavered" },
        { "'It's warm here,' says Parker, and neither of her voices is listening.", when = "!wavered" },
      },
      next = "b_gone", cont = "Listen",
    },

    b_end_b = {
      place = "THE CALL",
      hud = "seal",
      enter = { set = { "reminded_vow" } },
      text = {
        "'Nobody died tonight, Parker. You said you would seal the ship if anyone else died. Nobody has.'",
        "'Didn't they?' she says, and both of her says it.",
      },
      next = "b_gone", cont = "Listen",
    },

    b_end_c = {
      place = "THE CALL",
      hud = "seal",
      enter = { set = { "listened_end" }, sync = 1 },
      text = {
        "You say nothing. You listen. Underneath her breathing, you hear another breath. Slower. Patient. Keeping time with hers, and then with yours.",
      },
      next = "b_gone", cont = "Listen",
    },

    b_gone = {
      place = "COMMAND DECK",
      enter = { air_set = 0, clue = "c_stable" },
      text = {
        { "You are already running when the line dies. It would not have mattered. You will check that arithmetic for the rest of your life.", when = "ran_to_deck" },
        { "A metallic snap. A brief hiss of static. Then the line goes dead.", when = "!ran_to_deck" },
        "You stare at the comm light, waiting for it to blink again. It doesn't.",
        "You run for the command deck. Her chair is empty, still spinning slightly from a recent movement. A mug of nutrient mix steams beside a half-written log entry:",
        "...nothing to fear if we keep breathing...",
        { "Below it, one more line, typed and deleted and typed again before she let it stand: 'Barris, I'm sorry about the doors.'", when = "trust>=3" },
        "The main display pulses softly in pale green. STATUS: STABLE. CREW STATUS: STABLE.",
        "You reach to kill the power. The words reappear. STABLE. STABLE. STABLE.",
        "Through the viewport, dust coils near the hull, turning lazily like breath drawn back into lungs.",
        "'She's gone,' you whisper. You want to shout, to curse. Instead you whisper to the dark: 'You can hear me, can't you?'",
        "The hum beneath the floorplates rises to meet you, warm, steady, reassuring. Always, it seems to say. We're listening now.",
      },
      next = "b_alone", cont = "Stop trying to sleep",
    },

    ---------------------------------------------------------------- THE EMPTY SHIP
    b_alone = {
      place = "THE EMPTY SHIP",
      text = {
        { "You stop trying to sleep. Every time you close your eyes you see Parker's empty chair. You pace the main deck, running meaningless calibrations just to hear the consoles answer. The silence between each confirmation beep feels like static building in the walls.", when = "!r_b_alone" },
        { "Back on the deck. The consoles answer you politely. They have started to anticipate.", when = "r_b_alone" },
      },
      choices = {
        { "Recalibrate the oxygen sensors", to = "b_o2", when = "!v_b_o2" },
        { "Open a vent cover", to = "b_vent", when = "!v_b_vent" },
        { "Look out the viewport", to = "b_view", when = "!v_b_view" },
        { "Sit down in the command chair", to = "b_chair" },
      },
    },

    b_o2 = {
      place = "CONSOLE",
      enter = { clue = "c_richer" },
      text = {
        "Oxygen levels: rising. CO2: static. That is impossible.",
        "You run the check again. Same result. The air mix is skewing richer by the hour, yet your lungs feel light, easy. 'Faulty sensors,' you mutter, and recalibrate by hand. The readings correct, briefly, then drift back up, as if mocking you.",
        "You lean close. The bars are not flickering as they should. They are pulsing, like a slow mechanical heartbeat. Another console. Same thing.",
        "The readouts are clean but wrong, numbers too stable, as though the system had learned what normal looks like and was now performing it for you.",
      },
      next = "b_alone", cont = "Back to the deck",
    },

    b_vent = {
      place = "VENT",
      enter = { clue = "c_frost" },
      text = {
        "You unscrew a vent cover and peer inside. Fine dust coats the filters, glittering faintly in the worklight. You brush a hand across it. The motes swirl, then settle, but not randomly. They trace faint, branching lines, like frost forming on glass.",
        "Gray's voice surfaces in memory: The planet is unclean. Then Johnson's, laughing: Maybe you should bless it. And Parker's last words: It's inside the walls now.",
      },
      choices = {
        { "Breathe out slowly and watch what it does", to = "b_breath" },
        { "Screw the cover back on", to = "b_alone" },
      },
    },

    b_breath = {
      place = "VENT",
      enter = { set = { "breath_test" }, sync = 2, clue = "c_breath" },
      text = {
        "When you exhale the dust trembles. When you inhale it stills. You try again, a deliberate breath in, a slow breath out. The dust follows, as if syncing to your rhythm.",
        "'Feedback,' you tell the empty room. 'Airflow. Static charge.' Your voice sounds too loud, and a beat later, from the vent, it sounds too loud again.",
      },
      next = "b_alone", cont = "Back to the deck",
    },

    b_view = {
      place = "VIEWPORT",
      enter = { sync = 1, clue = "c_map" },
      text = {
        "Outside the plain is white and still. But the surface isn't flat anymore. Filaments of darker dust stretch and curl, connecting, separating, reforming. Almost like a schematic. A neural map, sketched in shifting ash.",
        "You press your hand to the glass. The warmth that meets your glove isn't from the ship's systems. It feels alive.",
        "Recording. Learning. Watching.",
        "It wasn't invading. It was observing. Like an engineer studying a machine. Like a mind learning to breathe.",
      },
      next = "b_alone", cont = "Back to the deck",
    },

    ---------------------------------------------------------------- THE LONG HOUR
    b_chair = {
      place = "COMMAND CHAIR",
      text = {
        "You lose track of time. Hours, maybe days, though the chronometer insists it has been less than one rotation.",
        "You sit by the viewport, helmet off. The air has a faint sweetness now, like burnt sugar and rain, not unpleasant, just unfamiliar. The hum under the deck has deepened, slower, steadier, until it matches your pulse.",
        "You exhale. The ship seems to exhale with you.",
        { "You stopped noticing a while ago which of you starts the breath.", when = "sync>=5" },
      },
      next = "b_voices", cont = "Listen",
    },

    b_voices = {
      place = "COMMS",
      enter = { clue = "c_voices" },
      text = {
        "At first you think it's feedback from an open comm channel. Then comes the sound of breathing, distorted by static. A voice follows.",
        "'Air recycles... flesh recycles...' Gray's calm, prayerful tone, carried faintly through the comms. 'Gray?' you say softly. '...spirit endures...'",
        "Her voice overlaps with another, Johnson's lazy drawl, words slurred with laughter. 'Maybe you should bless it, Gray. Can't hurt, right?' And then Parker, thinner, stretched by interference. 'It's in the air, Barris. Don't open...'",
        "'Stop.' You press your palms to your ears but the voices bleed through the metal, through the hum, layered like a recording out of sync. Then the static begins to pulse, faster, slower, until it settles perfectly in rhythm with your heartbeat.",
        "You whisper to the ship, half out of fear, half out of awe. 'What are you?'",
      },
      next = "b_answer", cont = "Wait",
    },

    b_answer = {
      place = "COMMS",
      text = {
        "The hum rises, soft and melodic. For a heartbeat it sounds almost like words. '...watching...' '...breathing...' '...home...'",
        "The dust on the display swirls into delicate concentric rings, rippling outward like the echo of your own voice.",
      },
      choices = {
        { "'Not trying to kill us, are you?'", to = "b_smile" },
        { "'Stay out of my head.'", to = "b_cold" },
        { "Say nothing. Let it speak.", to = "b_quiet" },
      },
    },

    b_smile = {
      place = "COMMS",
      enter = { sync = 2 },
      text = {
        "'Not trying to kill us, are you?' you say, almost smiling.",
        "The hum changes pitch, a low vibration that resonates through the floor. It isn't hostile. It sounds amused.",
        "'Yeah,' you say. 'I didn't think so.' The laughter that comes back isn't quite yours, a fraction delayed, a shade too deep. It makes you smile anyway.",
      },
      next = "b_together", cont = "Close your eyes",
    },

    b_cold = {
      place = "COMMS",
      enter = { set = { "refused_voice" }, sync = -1 },
      text = {
        "'Stay out of my head.'",
        "The hum drops away like a hand removed. For a moment there is only the ordinary sound of an ordinary ship, and it is the loneliest sound you have ever heard.",
        "Then, soft, from every vent, in your voice: 'stay out of my head.' Repeated kindly, the way you would to a child who had said something sad. It isn't mockery. It is learning.",
      },
      next = "b_together", cont = "Close your eyes",
    },

    b_quiet = {
      place = "COMMS",
      enter = { sync = 1 },
      text = {
        "You say nothing. The rings widen across the display. The hum waits, with a courtesy that feels almost like respect, and then, when you still say nothing, it begins to hum something that has the shape of a lullaby.",
      },
      next = "b_together", cont = "Close your eyes",
    },

    b_together = {
      place = "THE LONG HOUR",
      enter_if = { { when = "sync>=7", set = { "said_dust" } } },
      text = {
        "You close your eyes. The hum rises again, softer this time, and in it you think you hear them all breathing together: Gray, Johnson, Parker, one continuous rhythm. It fills the ship. It fills you.",
        { "'I am Dust,' you whisper, and the words are out before you decided anything. Your mouth knew them already. 'I harm nothing.'", when = "said_dust" },
      },
      choices = {
        { "'I am Dust. I harm nothing.'", to = "b_dust", when = "!said_dust", set = { "said_dust" }, sync = 2 },
        { "'My name is Leo Barris.'", to = "b_dust", when = "!said_dust", set = { "named_self" }, sync = -1 },
        { "Say nothing", to = "b_dust", when = "!said_dust" },
        { "Let it come", to = "b_dust", when = "said_dust" },
      },
    },

    b_dust = {
      place = "THE LONG HOUR",
      text = {
        { "The hum responds, warm, enveloping, almost tender. And for the first time since waking, you feel something that almost resembles peace.", when = "said_dust" },
        { "The hum answers in a voice that is almost yours: 'Leo Barris. Yes.' It says your name like someone setting down something precious. For the first time since waking, you feel something that almost resembles peace.", when = "named_self & !said_dust" },
        { "The hum goes on without you, and you let it. It is not asking for anything. For the first time since waking, you feel something that almost resembles peace.", when = "!said_dust & !named_self" },
        "You drift, half dreaming, the hum stretching thinner until it sounds like wind over glass.",
        "Then silence.",
      },
      next = "b_dream1", cont = "Sleep",
    },

    ---------------------------------------------------------------- THE DREAM
    b_dream1 = {
      place = "SOMEWHERE",
      text = {
        "You wake, or think you do.",
        "The ship is gone. No hum. No consoles. No air to breathe. Just a silence vast enough to have weight.",
        "You stand on an open plain that is not ground so much as reflection, a mirrored expanse stretching in every direction. The stars aren't above you any more. They are beneath you, smouldering like embers scattered through glass. Each one pulses in rhythm with your heartbeat.",
        "You take a breath, or imagine taking one, and the light beneath your feet flares, a slow ripple spreading outward, endlessly.",
        "'Am I dreaming?' you ask. Your voice doesn't carry. It folds into the air and comes back softer.",
      },
      next = "b_dream2", cont = "Look down",
    },

    b_dream2 = {
      place = "SOMEWHERE",
      text = {
        "Your body is still there, mostly, the outline of a suit, the faint glow of its seams, but it is thinning, the edges unravelling into light. You can see through your own hand now, the veins drawn in silver fire.",
        "'Not dreaming,' you murmur. 'Then what...' A warmth moves through you, deep and quiet, like the feeling before sleep.",
        "Somewhere, distant but clear, breathing. Not mechanical now, not human, just alive. Each exhale reshapes the light, drawing patterns through the dust until the whole plain shimmers in fractal webs. You recognise the shapes: the filaments outside the viewport, vast and radiant, looping into one another. They pulse once, twice. Listening.",
        "'Is this you?'",
        "The answer comes not in words but in motion, the dust swelling, luminous, touching the edges of your dissolving outline. A voice inside you, and all around you:",
        "'You are not separate.'",
      },
      choices = {
        { "Try to step back", to = "b_d3a" },
        { "Reach for the shapes drifting in the glow", to = "b_d3b" },
        { "Hold on to your name", to = "b_d3c" },
      },
    },

    b_d3a = {
      place = "SOMEWHERE",
      text = {
        "You try to step back, but there is no direction to move in. Every path is the same light.",
      },
      next = "b_dream_end", cont = "Breathe",
    },

    b_d3b = {
      place = "SOMEWHERE",
      enter = { sync = 1 },
      text = {
        "For a moment you think you see them: shadows of Gray, Parker, Johnson, drifting through the glow, serene, untroubled.",
        "You reach out, but your hand is only light now, trembling with their same pulse. 'Are we,' you begin.",
      },
      next = "b_dream_end", cont = "Breathe",
    },

    b_d3c = {
      place = "SOMEWHERE",
      enter = { set = { "held_name" }, sync = -1 },
      text = {
        "You hold the word like a coin in a closed hand. Leo. Leo. Leo.",
        "The light goes around it, the way water goes around a stone. It doesn't push. It doesn't need to. It has all the time there is.",
      },
      next = "b_dream_end", cont = "Breathe",
    },

    b_dream_end = {
      place = "SOMEWHERE",
      text = {
        "Breath merges with light. Light becomes sound. Sound becomes thought. Thought becomes we.",
        "You feel the boundaries of your body dissolve, the sensation of lungs replaced by rhythm, the pulse of blood by vibration.",
        "'Home,' the voice whispers, both inside you and infinite.",
        "You open your mouth to speak again, but there is no breath left to shape the sound. Only the rhythm remains.",
        "Breath. Light. Breath. Light. I am...",
      },
      next = "a4_start", cont = "Wake",
    },
  },
}
