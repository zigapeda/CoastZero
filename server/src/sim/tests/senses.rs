//! Wahrnehmung der Bots: Sichtfeld, sichtbare Fläche, Hören und Umdrehen.

use super::super::bots::Mode;
use super::*;

/// Rollbahn: eben und ohne Deckung.
const AT: (f32, f32) = (25.0, -10.0);

fn field() -> (World, Pilot, usize) {
    let mut w = world(Config { rotation: on("flugplatz", false), ..quiet() });
    let p = Pilot::join(&mut w, "A", Class::Rifle);
    let bot = add_bot_at(&mut w, AT.0, AT.1);
    w.soldiers[bot].class = Class::Rifle;
    // Nur dieser Bot, ohne eigene Aufträge.
    w.cfg.difficulty = DUMMY;
    w.soldiers[bot].bot.as_mut().unwrap().mode = Mode::Guard;
    (w, p, bot)
}

/// Mensch `d` Meter südlich; der Bot blickt um `off` daran vorbei.
fn face(w: &mut World, p: &mut Pilot, bot: usize, d: f32, off: f32) {
    p.place(w, AT.0, AT.1 + d);
    let i = p.i(w);
    w.soldiers[i].fired_t = 10.0;
    w.soldiers[bot].yaw = wrap_angle(yaw_pitch_to(w.soldiers[bot].pos, w.soldiers[i].pos).0 + off);
}

/// Sekunden, bis der Bot den Menschen entdeckt.
fn secs(w: &mut World, bot: usize) -> Option<f32> {
    (1..=100).map(|n| n as f32 * 0.2).find(|_| w.notice(bot, 0.2).is_some())
}

#[test]
fn bots_only_see_what_is_in_front_of_them() {
    let (mut w, mut p, bot) = field();
    for (off, seen) in [(0.0f32, true), (50.0, true), (-50.0, true), (60.0, false), (-60.0, false), (180.0, false)] {
        for mode in [Mode::Guard, Mode::Move, Mode::Search] {
            face(&mut w, &mut p, bot, 30.0, off.to_radians());
            w.soldiers[bot].bot.as_mut().unwrap().mode = mode;
            assert_eq!(!w.sense(bot).is_empty(), seen, "{off}° {mode:?}");
        }
    }
    face(&mut w, &mut p, bot, 95.0, 0.0);
    assert!(!w.sense(bot).is_empty());
    face(&mut w, &mut p, bot, 110.0, 0.0);
    assert!(w.sense(bot).is_empty(), "weiter schießen sie auch nicht");
}

#[test]
fn the_less_there_is_to_see_the_longer_it_takes() {
    let time = |d: f32, low: bool, wall: Option<f32>| {
        let (mut w, mut p, bot) = field();
        face(&mut w, &mut p, bot, d, 0.0);
        let i = p.i(&w);
        w.soldiers[i].crouching = low;
        if let Some(h) = wall {
            let at = w.soldiers[i].pos;
            w.level.blocks.push(crate::level::Block { min: v3(at.x - 3.0, at.y - 1.0, at.z - 1.2), max: v3(at.x + 3.0, at.y + h, at.z - 0.8), overhead: false, vault: false });
        }
        secs(&mut w, bot)
    };
    let (near, far) = (time(20.0, false, None).unwrap(), time(80.0, false, None).unwrap());
    let (head, far_head) = (time(20.0, false, Some(1.45)).unwrap(), time(80.0, false, Some(1.45)).unwrap());
    println!("frei {near} / {far}, nur Kopf {head} / {far_head}");
    assert!(near <= 0.45, "{near}");
    assert!((0.8..=1.8).contains(&far), "{far}");
    assert!((0.8..=2.0).contains(&head), "{head}");
    assert!((4.0..=7.0).contains(&far_head), "{far_head}");
    assert!(time(80.0, true, None).unwrap() > far, "geduckt fällt man später auf");
    assert_eq!(time(20.0, false, Some(2.2)), None, "ganz verdeckt");
}

#[test]
fn attention_fades_but_a_known_enemy_is_not_lost() {
    let (mut w, mut p, bot) = field();
    face(&mut w, &mut p, bot, 80.0, 0.0);
    assert!(w.notice(bot, 0.4).is_none());
    // Kurz weg: Der Verdacht ist verflogen, und es dauert wieder so lange.
    face(&mut w, &mut p, bot, 80.0, 3.0);
    assert!(w.notice(bot, 4.0).is_none());
    face(&mut w, &mut p, bot, 80.0, 0.0);
    assert!(w.notice(bot, 0.4).is_none());
    // Im Gefecht verliert er ihn nicht, nur weil sich der Blick kurz abwendet.
    let b = w.soldiers[bot].bot.as_mut().unwrap();
    b.mode = Mode::Combat;
    b.foe = Some(super::super::bots::Foe::Soldier(p.id));
    face(&mut w, &mut p, bot, 80.0, 1.2);
    assert!(w.notice(bot, 0.2).is_some());
}

/// Läuft oder schleicht im Rücken des Bots quer vorbei; meldet, ob er sich umgedreht hat.
fn turns(d: f32, buttons: u8, stance: u8) -> bool {
    let (mut w, mut p, bot) = field();
    face(&mut w, &mut p, bot, d, std::f32::consts::PI);
    let guard = w.soldiers[bot].bot.as_ref().unwrap().spot.0;
    let away = w.soldiers[bot].yaw;
    w.level.guards[guard].yaw = away;
    p.cmd.yaw = std::f32::consts::FRAC_PI_2;
    (p.cmd.buttons, p.cmd.stance) = (buttons, stance);
    (0..15).any(|_| {
        p.run(&mut w, 1);
        wrap_angle(w.soldiers[bot].yaw - away).abs() > 1.4
    })
}

#[test]
fn bots_hear_steps_behind_them_but_not_sneaking() {
    assert!(turns(6.5, BTN_FWD | BTN_SPRINT, 0), "Rennen");
    assert!(!turns(11.0, BTN_FWD | BTN_SPRINT, 0), "zu weit weg");
    assert!(turns(3.5, BTN_FWD, 0), "Gehen");
    assert!(!turns(7.0, BTN_FWD, 0), "Gehen ist leiser");
    assert!(!turns(3.0, BTN_FWD, STANCE_CROUCH), "Schleichen");
    assert!(!turns(3.0, 0, 0), "Stillstehen");
}

#[test]
fn a_shot_or_hit_from_behind_turns_a_bot_around_without_a_jump() {
    for hit in [false, true] {
        let (mut w, mut p, bot) = field();
        face(&mut w, &mut p, bot, 60.0, std::f32::consts::PI);
        let (i, from) = (p.i(&w), w.soldiers[bot].yaw);
        w.soldiers[i].fired_t = 0.0;
        if hit {
            w.damage_soldier(bot, 10.0, p.id, w.soldiers[i].pos, w.soldiers[bot].pos);
        }
        let mut last = from;
        for _ in 0..30 {
            p.run(&mut w, 1);
            let now = w.soldiers[bot].yaw;
            assert!(wrap_angle(now - last).abs() < 0.2, "springt um {}", wrap_angle(now - last));
            last = now;
        }
        let to = yaw_pitch_to(w.soldiers[bot].pos, w.soldiers[i].pos).0;
        assert!(wrap_angle(last - to).abs() < 0.3, "Treffer {hit}: blickt nicht zum Schützen");
    }
}

#[test]
fn a_silencer_hides_a_shot_from_all_but_close_bots() {
    for (d, quiet, heard) in [(60.0, false, true), (60.0, true, false), (15.0, true, true)] {
        let (mut w, mut p, bot) = field();
        face(&mut w, &mut p, bot, d, std::f32::consts::PI);
        let i = p.i(&w);
        (w.soldiers[i].fired_t, w.soldiers[i].fired_quiet) = (0.0, quiet);
        w.listen(bot);
        assert_eq!(w.soldiers[bot].bot.as_ref().unwrap().senses.noise().is_some(), heard, "{d} m, Schalldämpfer: {quiet}");
    }
}
