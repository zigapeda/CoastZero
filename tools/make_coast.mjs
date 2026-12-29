// Erzeugt die Höhen- und Farbraster sowie die Bauten der Küste.
// Aufruf aus dem Projektordner: node tools/make_coast.mjs
import { writeFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const xmin = -156;
const xmax = 156;
const zmin = -192;
const zmax = 300;
const roads = [
    [[-24, 123], [-38, 95], [-47, 60], [-53, 30], [-66, 3], [-69, -34], [-62, -72], [-58, -104], [-28, -141]],
    [[28, 121], [40, 95], [47, 60], [51, 30], [63, 2], [65, -38], [60, -74], [57, -106], [27, -141]],
];
const craters = [
    [-58, 106, 6], [58, 112, 5], [-9, 92, 7], [22, 82, 5], [89, 98, 8], [-98, 104, 6],
    [-66, 62, 6], [70, 48, 6], [8, 48, 6], [-112, 52, 7], [114, 62, 5],
];
// Der Strand steigt vom Wasser bis BEACH_TOP in drei gleich langen Stufen an, jede steiler als die vorige (Meter Anstieg).
const BEACH_TOP = 21;
const BEACH_RISE = [2, 4, 7];
const BEACH_HEIGHT = BEACH_RISE.reduce((sum, v) => sum + v, 0);

function smooth(a, b, v) {
    const t = Math.max(0, Math.min(1, (v - a) / (b - a)));
    return t * t * (3 - 2 * t);
}

function distance(x, z, path) {
    let best = Infinity;
    for (let i = 1; i < path.length; i++) {
        const [ax, az] = path[i - 1];
        const [bx, bz] = path[i];
        const dx = bx - ax;
        const dz = bz - az;
        const t = Math.max(0, Math.min(1, ((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz)));
        best = Math.min(best, Math.hypot(x - ax - t * dx, z - az - t * dz));
    }
    return best;
}

function roadDistance(x, z) {
    return Math.min(...roads.map(road => distance(x, z, road)));
}

function shore(x) {
    return 138 + 3 * Math.cos(x * 0.051) + 2.5 * Math.sin(x * 0.027);
}

// Strandfestung um Ziel A: in den Hang eingelassene Laufgräben (3 m breit) mit Betonkanten, dazwischen Grasinseln.
// Alle Maße liegen auf dem 3-m-Raster des Geländes; die Kanten verdecken die Böschung zwischen Grabensohle und Oberkante.
const FORT_FLOOR = 11.8;
const FORT_TOP = 13.2;
function fort(x, z) {
    const a = Math.abs(x);
    // Kommandobunker mit Gräben ringsum, Quergräben vorn und hinten, Außengräben, MG-Bunker an der Kante
    if (a <= 24 && z >= 0 && z <= 18 && (a <= 9 || a >= 21 || z <= 3 || z >= 15)) return FORT_FLOOR;
    if (a >= 12 && a <= 24 && z >= 18 && z <= 27) return FORT_FLOOR;
    // Rampen: hinten in der Mitte und an beiden Enden des vorderen Grabens
    if (a <= 3 && z < 0 && z >= -6) return z === -3 ? 12.3 : 12.8;
    if (a > 24 && a <= 30 && z >= 15 && z <= 18) return a === 27 ? 12.3 : 12.8;
    if (a <= 27 && z >= -3 && z <= 21 && !(a > 9 && z > 18)) return FORT_TOP;
    return null;
}

function height(x, z) {
    const coast = shore(x) - z;
    if (coast < 0) return -5 * smooth(0, 29, -coast) - Math.min(2, -coast * 0.035);
    const third = coast / (shore(x) - BEACH_TOP) * 3;
    const beach = BEACH_RISE.reduce((sum, v, i) => sum + v * Math.max(0, Math.min(1, third - i)), 0);
    const rise = (16 - BEACH_HEIGHT) * smooth(27, -87, z);
    const inland = 3.5 * smooth(-107, -156, z);
    const ridge = 5.8 * smooth(21, -32, z) * (1 - smooth(-77, -117, z))
        * smooth(6, 25, roadDistance(x, z));
    const dunes = (0.65 * Math.sin(x * 0.17 + z * 0.18) + 0.35 * Math.cos(x * 0.09 - z * 0.22))
        * smooth(10, 25, coast) * (1 - smooth(-3, -58, z)) * (1 - 0.65 * smooth(15, 40, z));
    const pits = craters.reduce((sum, [cx, cz, r]) => {
        const d = Math.hypot(x - cx, z - cz);
        return sum - 1.15 * (1 - smooth(r * 0.2, r, d));
    }, 0);
    let y = beach + rise + inland + ridge + dunes + pits;
    // Ebene Bauplätze: West- und Ostbunker, dazu die Strandfestung auf der Kante über dem Strand
    for (const [cx, cz, hx, hz, level, soft] of [[-62, -74, 19, 16, 15.8, 12], [60, -74, 19, 16, 15.8, 12], [0, 7.5, 30, 13.5, FORT_TOP, 12]]) {
        const edge = Math.max(Math.abs(x - cx) - hx, Math.abs(z - cz) - hz);
        y += (level - y) * (1 - smooth(0, soft, edge));
    }
    y = fort(x, z) ?? y;
    // Freies Schussfeld vor den MG-Bunkern
    if (z > 27 && z < 48 && Math.abs(x) >= 9 && Math.abs(x) <= 30) y = Math.min(y, FORT_FLOOR - 0.13 * (z - 27));
    // Trichter am flachen Ufer laufen nicht voll Wasser.
    return Math.max(y, Math.min(beach, 0.3));
}

function paint(x, z) {
    const coast = shore(x) - z;
    const noise = Math.sin(x * 0.91 + z * 0.33) + Math.cos(x * 0.37 - z * 0.81);
    if (coast < -5) return "b";
    const a = Math.abs(x);
    if (a < 25 && z > -1 && z < 19 && (a < 10 || a > 20 || z < 4 || z > 14) || a > 12 && a < 24 && z > 18 && z < 29) return "a";
    if (coast < 17 + noise * 2) return "s";
    if (roadDistance(x, z) < 4.7 + noise * 0.65) return "d";
    if (craters.some(([cx, cz, r]) => Math.hypot(x - cx, z - cz) < r + noise)) return "m";
    if (z > 20 + noise * 5) return noise < -0.5 - 0.9 * smooth(24, 50, z) ? "d" : "s";
    if (z < -140 && Math.abs(x) < 40) return "a";
    if (z < -31 && z > -112 && roadDistance(x, z) > 20 + noise * 2) return "b";
    return noise < -0.6 ? "h" : "g";
}

const lines = [
    '# Coast Zero – Küste. Erzeugt mit node tools/make_coast.mjs.',
    `bounds ${xmin} ${xmax} ${zmin} ${zmax}`,
    'labels A B C',
    'boatmin 133',
];
// Sandsäcke als schmale Reihe halber Würfel (0,5 m, 0,9 m hoch), lückenlos entlang der längeren Seite; man springt darüber.
const SANDBAG_CUBE = 0.5;
const round2 = v => Math.round(v * 100) / 100;
function sandbagRow(x, z, sx, sz, push) {
    const length = Math.max(sx, sz);
    const count = Math.max(1, Math.ceil(length / SANDBAG_CUBE));
    for (let i = 0; i < count; i++) {
        const u = (i + 0.5) * length / count - length / 2;
        push(sx >= sz ? round2(x + u) : x, sx >= sz ? z : round2(z + u));
    }
}
const box = (...values) => {
    const [x, z, sx, sz, , mat] = values;
    if (mat === 3) sandbagRow(x, z, sx, sz, (cx, cz) => lines.push(`box ${cx} ${cz} 0.5 0.5 0.9 3`));
    else lines.push(`box ${values.join(' ')}`);
};
const roof = (...values) => lines.push(`roof ${values.join(' ')}`);
const vehicle = (...values) => lines.push(`vehicle ${values.join(' ')}`);
const botVehicle = (...values) => lines.push(`botvehicle ${values.join(' ')}`);
const reserveVehicle = (...values) => lines.push(`reservevehicle ${values.join(' ')}`);

for (const [step, key, row] of [[3, 'grid', 'r'], [2, 'paint', 'p']]) {
    const grid = key === 'grid';
    const cols = (xmax - xmin) / step + Number(grid);
    const rows = (zmax - zmin) / step + Number(grid);
    lines.push(grid ? `grid ${xmin} ${zmin} ${step} ${cols} ${rows}` : `paint ${step} ${cols} ${rows}`);
    const offset = grid ? 0 : step / 2;
    for (let j = 0; j < rows; j++) {
        const z = zmin + j * step + offset;
        const values = Array.from({ length: cols }, (_, i) => {
            const x = xmin + i * step + offset;
            return grid ? Math.round(height(x, z) * 10) : paint(x, z);
        });
        lines.push(`${row} ${values.join(grid ? ' ' : '')}`);
    }
}

lines.push(
    '# Träger und Begleitschiff: Deckflächen und Rümpfe sind Teil der Kartenkollision.',
    'deck -32 234 96 28 90 2.8 carrier',
    'deck 43 228 58 16 90 2.8 warship',
);
box(-22, 241, 5, 15, 5.2, 8);
box(-22, 241, 2, 3, 10.5, 7);
// Das Kriegsschiff ist ein Kreuzer (Fahrzeug 8): Seine Aufbauten zeichnet und prüft das Spiel selbst, er fährt mit seinem Deck.
// "fwd" gilt nur beim Angriff vom Meer, "rev" nur beim Angriff vom Festland.
lines.push(
    // Die Boote liegen längsseits, knapp neben der Bordwand und vom Deck aus in Reichweite.
    'fwd reservevehicle 0 -48.4 211 0 18',
    'fwd vehicle 0 -15.6 211 0',
    'fwd vehicle 0 32.6 234 0',
    'fwd vehicle 1 27 114 0',
    'vehicle 8 43 228 -180',
    'fwd reservevehicle 2 -24 261 0 22',
    'fwd reservevehicle 3 -34 270 0 25',
    'rev vehicle 1 -7 -130 180',
    'rev vehicle 1 7 -130 180',
    'rev reservevehicle 2 17 -160 180 22',
    'rev reservevehicle 3 0 -118 180 25',
);
vehicle(5, -23, 194, 0);
vehicle(6, -42, 272, 180);
// Flak auch am Bug des Trägers, neben der Startbahn. Der Kreuzer hat eigene Türme und Bordflak.
vehicle(6, -43, 194, 0);
lines.push(
    'fwd botvehicle 1 -40 6 180',
    'fwd botvehicle 2 38 -4 180',
    'rev botvehicle 2 52 100 0',
);

lines.push('# Strand. Sperren bleiben zwischen den beiden Auffahrten befahrbar.');
for (let i = 0; i < 32; i++) {
    const x = -139 + i * 9;
    if (Math.abs(x + 24) < 9 || Math.abs(x - 28) < 9) continue;
    box(x, 120 + (i * 13 % 3) * 3, 2.1, 2.1, 1.4, 16);
    // Zweiter, lockerer Riegel auf halber Höhe
    const z = 66 + (i * 7 % 5) * 6;
    if (i % 2 && roadDistance(x, z) > 8) box(x, z, 2.1, 2.1, 1.4, 16);
}
for (const [x, z] of [
    [-111, 92], [-78, 103], [-55, 94], [4, 109], [60, 100], [82, 107], [114, 95],
    [-92, 60], [-28, 52], [6, 70], [64, 62], [92, 70], [126, 58], [-130, 70],
]) {
    box(x, z, 7, 1.1, 1.05, 3);
    box(x - 3.2, z - 2, 1.1, 4, 1.05, 3);
}
for (const [x, z, w, d] of [[-84, 27, 24, 1.8], [102, 27, 25, 1.8]]) {
    box(x, z, w, d, 1.7, 7);
}
// Stacheldraht (Material 34, je Feld 2 m): Zu Fuß springt man darüber, Kugeln gehen oberhalb der Knie hindurch.
for (const [x, z, fields] of [
    [-98, 112, 4], [-68, 84, 4], [-8, 104, 4], [12, 100, 4], [73, 114, 4], [102, 84, 4], [130, 104, 4],
    [-122, 90, 4], [-80, 76, 4], [-14, 76, 4], [10, 84, 3], [78, 74, 4], [112, 76, 4], [-134, 58, 4],
    [-96, 44, 4], [-20, 60, 4], [-4, 58, 4], [20, 62, 4], [86, 46, 4], [108, 48, 4],
]) {
    for (let i = 0; i < fields; i++) box(x + (i - (fields - 1) / 2) * 2, z, 2, 0.6, 0.6, 34);
}
// Zerstörte Panzer wie in der Stadt: gezeichnet von tank_wreck.gd (Drehung plus 360 je Zerstörungsbild),
// Kollision (Material 35) für Wanne, Turm und bei Bild 1 den abgesprengten Turm samt Rohr. 0 blickt nach Norden.
for (const [x, z, yaw, look] of [[-84, 92, 0, 1], [-12, 116, 0, 2], [7, 62, 0, 0], [92, 60, 270, 2], [74, 92, 0, 1], [-104, 66, 90, 0]]) {
    const y = height(x, z);
    lines.push(`deco ${x - 2.25} ${round2(y)} ${z - 2.25} ${x + 2.25} ${round2(y + 2)} ${z + 2.25} 12 ${yaw + 360 * look}`);
    const parts = [[-2.25, -3.25, 2.25, 3.25, 2]];
    if (look === 1) parts.push([2.75, 0, 5.5, 3, 1.1], [3.875, -3.5, 4.375, 0, 0.9]);
    else parts.push([-1.375, -1.25, 1.375, 1.875, 3]);
    for (let [x0, z0, x1, z1, h] of parts) {
        for (let i = 0; i < yaw / 90; i++) [x0, z0, x1, z1] = [z0, -x0, z1, -x1];
        box(round2(x + (x0 + x1) / 2), round2(z + (z0 + z1) / 2), Math.abs(x1 - x0), Math.abs(z1 - z0), h, 35);
    }
}
// Strandfestung (Geländeform in fort): Betonkanten, auf denen man steht und die man mit einem Sprung erklimmt.
const FORT_ROOM = 2.7;
const kerb = (x0, z0, x1, z1) => box((x0 + x1) / 2, (z0 + z1) / 2, x1 - x0, z1 - z0, 0.75, 7);
const wall = (x0, z0, x1, z1, h = FORT_ROOM) => box(round2((x0 + x1) / 2), round2((z0 + z1) / 2), round2(x1 - x0), round2(z1 - z0), h, 7);
kerb(-12, 18, 12, 21);
for (const side of [-1, 1]) {
    // auf der Westseite gespiegelt
    const both = (make, x0, z0, x1, z1, h) => make(Math.min(side * x0, side * x1), z0, Math.max(side * x0, side * x1), z1, h);
    both(kerb, 3, -3, 27, 0);
    both(kerb, 24, 0, 27, 15);
    // Grasinsel mit umlaufender Kante, darauf Kisten
    both(kerb, 9, 3, 21, 6);
    both(kerb, 9, 12, 21, 15);
    both(kerb, 9, 6, 12, 12);
    both(kerb, 18, 6, 21, 12);
    box(side * 15, 9, 2, 2, 1.2, 1);
    // Kommandobunker: Eingänge hinten und an den Seiten, vorn ein Sehschlitz über den Graben hinweg
    both(wall, 5, 3, 6, 7.8);
    both(wall, 5, 10.2, 6, 15);
    both(wall, 2.2, 3, 5, 4);
    both(wall, 3.4, 14, 5, 15);
    both(wall, 0, 14, 3.4, 15, 1.5);
    box(side * 2.6, 12, 0.8, 0.8, FORT_ROOM, 7);
    // Kisten auf den Kanten; sie halten auch Bot-Panzer davon ab, auf die Anlage zu fahren
    for (const [x, z] of [[3, 19.5], [8.5, 19.5], [4, -1.5], [9.5, -1.5]]) box(side * x, z, 1.4, 1.2, 1.95, 1);
    // MG-Bunker: Eingang aus dem vorderen Graben, Schießscharten zum Strand und zur Flanke
    both(wall, 12, 18, 15.8, 19);
    both(wall, 18.2, 18, 24, 19);
    both(wall, 12, 19, 13, 27);
    both(wall, 23, 19, 24, 21);
    both(wall, 23, 21, 24, 24.5, 1.3);
    both(wall, 23, 24.5, 24, 27);
    both(wall, 13, 26, 15.8, 27, 1.3);
    both(wall, 20.2, 26, 23, 27, 1.3);
    box(side * 18, 21.6, 0.8, 0.8, FORT_ROOM, 7);
    box(side * 21.8, 20, 1.4, 1.2, 1.2, 1);
    roof(side * 18, 22.5, 13, 10, 0.6, 7, FORT_ROOM);
}
roof(0, 9, 13, 13, 0.6, 7, FORT_ROOM);
box(-44, 24, 3, 3, 1.5, 4);
box(46, 9, 3, 4, 1.8, 4);
for (const [center, sign] of [[-62, -1], [60, 1]]) {
    const z = -74;
    // Zwei Durchgänge je Anlage; die Decke liegt über der freien Innenfläche.
    for (const side of [-1, 1]) {
        box(center + side * 13, z, 1.6, 19, 4.0, 7);
        box(center + side * 8, z - 9, 10.5, 1.6, 4.0, 7);
        box(center + side * 9.5, z + 9, 8, 1.6, 4.0, 7);
    }
    roof(center, z, 28, 21, 0.8, 7, 3.9);
    box(center + sign * 9, z + 1, 4, 1.0, 1.1, 3);
    box(center - sign * 9, z - 3, 3, 1.0, 1.1, 3);
    box(center + sign * 8, z + 16, 6, 1.2, 1.0, 3);
    botVehicle(5, center, z + 4, 180);
    botVehicle(6, center + sign * 14, z + 17, 180);
}
for (const [a, b] of [[-151, -83], [-49, 48], [80, 156]]) {
    for (let x = a; x < b; x += 8) {
        box(x, -46 + 2 * Math.sin(x * 0.2), 8.5, 4 + Math.abs(x % 3), 3.5, 4);
    }
}
// MG-Stellungen wie auf der Insel: niedriger Sandsackbogen zur Blickrichtung (hier zur See), hinten offen.
for (const [x, z] of [[-18, 25.6], [18, 25.6], [-53, -58], [51, -58]]) {
    for (let k = -11; k <= 11; k++) {
        const a = (180 + k * 9) * Math.PI / 180;
        lines.push(`box ${(x - Math.sin(a) * 1.9).toFixed(2)} ${(z - Math.cos(a) * 1.9).toFixed(2)} 0.5 0.5 0.9 3`);
    }
    botVehicle(7, x, z, 180);
}
for (let i = 0; i < 32; i++) {
    const x = (i * 97 % 287) - 144;
    const z = -16 - (i * 31 % 104);
    if (roadDistance(x, z) > 9 && [60, -62].every(cx => Math.hypot(x - cx, z + 74) > 24)) {
        box(x, z, 0.52, 0.52, 5, 5);
    }
}

lines.push('# Rote Basis. Von hier rückt die Garnison nach. Kein Einnahmeziel.');
for (const x of [-33, 33]) {
    box(x, -153, 17, 12, 5.5, 8);
    box(x, -134, 19, 1.6, 2.8, 7);
    box(x * 1.48, -158, 1.6, 49, 3.2, 7);
}
box(0, -174, 28, 12, 6, 8);
box(0, -185, 98, 1.6, 3.2, 7);
for (const x of [-17, 17]) {
    for (const dx of [-1.6, 1.6]) {
        for (const dz of [-1.6, 1.6]) box(x + dx, -137 + dz, 0.5, 0.5, 5, 1);
    }
    lines.push(`prop tower ${x} -137 1`);
}

// Erst der Strand, dann beide Bunker in beliebiger Reihenfolge.
lines.push('sections 1 2 2', 'obj 0 0 9 15 Strandkopf', 'obj 1 -62 -74 15 Westbunker', 'obj 2 60 -74 15 Ostbunker');
// Die Plätze gehen der Reihe nach an die Spieler: je zwei auf den Träger, einer aufs Kriegsschiff.
const carrierSpots = [[-43, 213, 90], [-40, 207, 90], [-21, 210, -90], [-24, 205, -90], [-40, 219, 90], [-23, 220, -90]];
const warshipSpots = [[37, 220, 90], [41, 218, 90], [37, 242, 90]];
warshipSpots.forEach((spot, i) => {
    for (const own of carrierSpots.slice(i * 2, i * 2 + 2)) lines.push(`spawn 0 ${own.join(' ')}`);
    lines.push(`spawn 0 ${spot.join(' ')} Kriegsschiff`);
});
lines.push('spawn 1 -62 -74 0', 'spawn 2 60 -74 0');
const guards = [
    [[0, 8], [-2.5, 16.5], [2.5, 16.5], [-10, 16.5], [10, 16.5], [-15, 22.5], [15, 22.5], [-7.5, 6], [7.5, 6], [-22.5, 8], [22.5, 8], [-15, 1.5], [15, 1.5], [0, -10]],
    [[-62, -76], [-61, -70], [-66, -76], [-58, -75], [-68, -69], [-55, -78], [-65, -81], [-57, -67]],
    [[60, -76], [61, -70], [56, -75], [65, -76], [54, -78], [66, -71], [55, -68], [62, -82]],
];
guards.forEach((posts, stage) => {
    for (const [x, z] of posts) lines.push(`guard ${stage} ${x} ${z} 180`);
    for (const x of [-12, 0, 12]) lines.push(`botspawn ${stage} ${x} ${-150 - stage * 4}`);
});

lines.push('# Gegenrichtung: Angriff aus der roten Basis, Nachschub der Verteidiger von der Seeseite.');
for (const [x, z] of [[-10, -150], [0, -150], [10, -150], [-5, -156], [5, -156], [0, -144], [-10, -144], [10, -144]]) {
    lines.push(`rev spawn 2 ${x} ${z} 180`);
}
[
    [[-24, 126], [0.5, 130], [28, 126]],
    [[-25, -5], [-46, 5], [-10, -5]],
    [[25, -5], [46, 5], [10, -5]],
].forEach((spots, goal) => {
    for (const [x, z] of spots) lines.push(`rev botspawn ${goal} ${x} ${z}`);
});

writeFileSync(new URL('../client/level/coast.txt', import.meta.url), lines.join('\n') + '\n');
// Begehbare Gebäude, Kulisse und Büsche wie auf der Insel (tools/rooms.py, clutter.py, bushes.py, nur Python-Standardbibliothek)
for (const tool of ['rooms.py', 'clutter.py', 'bushes.py', 'lockers.py']) {
  execFileSync('python3', [fileURLToPath(new URL(tool, import.meta.url)), fileURLToPath(new URL('../client/level/coast.txt', import.meta.url))], { stdio: 'inherit' });
}
