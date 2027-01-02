// Erzeugt die Map "Letztes Signal": zwei Serpentinen einen steilen Berg hinauf zu einem Bunker, der im Gipfel steckt.
// Draußen gibt es einen Hubschrauber und Luftabwehr. Vom Bunkerdach aus sieht man Teile des Wegs ein; Start und
// Ostkehre liegen hinter Felsschultern. Im Bunker geht es zu Fuß weiter: drei Tore oder der Bergpfad übers Dach,
// dann über drei Ebenen hinunter bis zum Fuß der Rakete.
// Aufruf aus dem Projektordner: node tools/make_silo.mjs [sicht]   ("sicht" zeigt, wo man vom Dach aus gesehen wird)
import { writeFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const xmin = -88, xmax = 88, zmin = -168, zmax = 84;
const cell = 2;
/// Steiler geht es nicht zu Fuß (Höhenmeter je Meter).
const climb = 0.6;
/// Bunkerboden, Oberkante des Dachs und Grund des Raketenschachts
const F = 40, R = 48, PIT = 20;
/// Boden der Wartungsebene zwischen Bunkerboden und Schachtgrund
const MID = 30;
const CEIL = R - 1;
/// Fuß des Bergs, auf den die Flanken abfallen
const FOOT = 6;

// Bahnen des Wegs: x, z, halbe Breite, Höhe. Jede endet im Scheitel einer Kehre, dort beginnt die nächste.
const legs = [
    [[-16, 66, 11, 11], [-34, 63, 10, 11.2], [-48, 61, 9, 11.4], [-61, 51, 10, 11.7]],
    [[-61, 51, 10, 11.7], [-47, 40, 8, 12.8], [-15, 38, 7, 15], [15, 37, 7, 16.8], [46, 36, 8, 18.4], [61, 25, 10, 19]],
    [[61, 25, 10, 19], [47, 14, 8, 19.6], [15, 12, 7, 20.9], [-15, 11, 7, 22.2], [-40, 10, 8, 24.4], [-57, 2, 8, 30], [-58, -13, 8, 35.5], [-46, -23, 8, 39.5], [-32, -24, 8, F]],
];
/// Vorplatz des Bunkers
const yard = [-34, -32, 45, -18];
// Fels oberhalb jeder Bahn: [x von, x bis, Höhe über der oberen Bahn]. Rippen nehmen die Sicht, 0 ist eine Lücke.
const rims = [
    [[-90, 90, 8]],
    [[-90, -36, 3], [-36, -12, 0], [-12, 6, 3.5], [6, 28, 0], [28, 90, 5.5]],
    [[-90, -30, 4.5], [-30, -6, 0], [-6, 6, 2.6], [6, 32, 0], [32, 90, 3]],
];

const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const mix = (a, b, t) => a + (b - a) * clamp(t, 0, 1);
const smooth = (a, b, v) => { const t = clamp((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); };
const noise = (x, z) => 0.9 * Math.sin(x * 0.31 + z * 0.17) + 0.8 * Math.cos(x * 0.13 - z * 0.37);

/// Catmull-Rom durch die Stützpunkte einer Bahn.
const curves = legs.map(points => {
    const out = [];
    for (let i = 0; i < points.length - 1; i++) {
        const p = [points[Math.max(0, i - 1)], points[i], points[i + 1], points[Math.min(points.length - 1, i + 2)]];
        for (let k = 0; k < 10; k++) {
            const t = k / 10;
            out.push([0, 1, 2, 3].map(a => 0.5 * (2 * p[1][a] + (p[2][a] - p[0][a]) * t
                + (2 * p[0][a] - 5 * p[1][a] + 4 * p[2][a] - p[3][a]) * t * t
                + (3 * p[1][a] - p[0][a] - 3 * p[2][a] + p[3][a]) * t * t * t)));
        }
    }
    out.push(points.at(-1));
    return out;
});

/// Abstand zum Rand der Bahn (innen negativ), zur Mitte und die Weghöhe an der nächsten Stelle.
function nearest(curve, x, z) {
    let best = { gap: Infinity };
    for (let i = 1; i < curve.length; i++) {
        const [ax, az, aw, ay] = curve[i - 1], [bx, bz, bw, by] = curve[i];
        const dx = bx - ax, dz = bz - az;
        const t = clamp(((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz), 0, 1);
        const d = Math.hypot(x - ax - t * dx, z - az - t * dz);
        const gap = d - (aw + (bw - aw) * t);
        if (gap < best.gap) best = { gap, d, y: ay + (by - ay) * t };
    }
    return best;
}

const rectGap = (x, z, [x0, z0, x1, z1]) => Math.hypot(Math.max(x0 - x, 0, x - x1), Math.max(z0 - z, 0, z - z1));

/// Bahnen 0 bis 2 und als letzte der Vorplatz
function lanes(x, z) {
    const all = curves.map(c => nearest(c, x, z));
    const g = rectGap(x, z, yard);
    all.push({ gap: g, d: g, y: F });
    return all;
}

/// Höhe der Felsrippe über der oberen Bahn und wie weit sie hier fehlt (0 bis 1).
function rim(k, x) {
    const list = rims[k];
    let [y, open] = [Math.max(0, list[0][2]), +(list[0][2] === 0)];
    for (const [from, , h] of list.slice(1)) {
        y = mix(y, h, (x - from + 1.5) / 3);
        open = mix(open, +(h === 0), (x - from + 1.5) / 3);
    }
    return [y, open];
}

const bunker = { x0: -36, x1: 36, z0: -126, z1: -32 };
/// Ab hier nach Norden ist der Berg bis zum Schachtgrund ausgehöhlt; Öffnung des Schachts in den Decken
const DEEP = -78, SHAFT = [-8, -100, 8, -82];

function height(x, z) {
    if (x > bunker.x0 && x < bunker.x1 && z > bunker.z0 && z <= bunker.z1) {
        return z <= DEEP ? PIT : F;
    }
    // Bergpfad an der Ostseite des Bunkers: vom Vorplatz hinauf aufs Dach
    if (x >= 36 && x <= 46 && z <= -32 && z >= bunker.z0 - 2) return mix(F, R, (-34 - z) / 20);
    // Schmaler Absatz rund ums Dach, dahinter der Gipfel
    if (z < -32) {
        const g = rectGap(x, z, [-40, bunker.z0 - 2, 46, -32]);
        if (g === 0) return R;
        const crags = 1 + 0.35 * Math.sin(x * 0.42 + 1.3) + 0.2 * Math.sin(x * 0.97);
        const back = smooth(-126, -138, z) * 17 * crags * smooth(60, 12, Math.abs(x + 6));
        const west = 8 * crags * smooth(-40, -46, x) * smooth(-34, -50, z);
        const drop = Math.max(0, -50 - x, x - 52, -141 - z);
        return Math.max(FOOT + noise(x, z), R + Math.min(1, g / 3) * (1.5 + 1.5 * noise(x, z)) + back + west - drop * 2.1);
    }
    const all = lanes(x, z);
    const inside = all.map((l, k) => [l.gap, k]).filter(([gap]) => gap <= 0).sort((a, b) => a[0] - b[0])[0];
    if (inside) return all[inside[1]].y;
    // Außenflanke: steil hinab zum Fuß des Bergs
    const edge = all.reduce((a, b) => (b.gap < a.gap ? b : a));
    const rough = noise(x, z) * Math.min(1, edge.gap / 4);
    const flank = Math.max(FOOT + noise(x, z), edge.y - 1.8 * edge.gap + 2 * rough);
    // Zwischen zwei Bahnen: unten steiler Fels, oben Felsrippen und Lücken
    for (let k = 0; k < 3; k++) {
        const apex = [-61, 61, -57][k];
        if (Math.sign(apex) * (apex - x) < 0) continue;
        if (z > centerZ(k, x) || z < (k === 2 ? -24 : centerZ(k + 1, x))) continue;
        const [low, high] = [all[k], all[k + 1]];
        const [ridge, open] = rim(k, x);
        const top = high.y + ridge + 0.35 * noise(x, z);
        const rib = mix(high.y, mix(low.y, top, low.gap / 4), high.gap / 2.5);
        // In einer Lücke fällt der Fels gleich an der Kante ab, die untere Bahn wird dort breiter.
        const inner = mix(rib, mix(high.y, low.y, high.gap / 4), open);
        // Neben dem Start reicht der Fels weiter nach Osten, damit ihn niemand von der Ostkehre aus einsieht.
        return mix(inner, Math.min(inner, flank), k === 0 && x > 0 ? (x - 16) / 6 : (Math.abs(x) - 56) / 6);
    }
    return flank;
}

/// Mitte der Bahn bei x, gemessen auf ihrem geraden Teil
function centerZ(k, x) {
    let best = [Infinity, 0];
    for (const [cx, cz] of curves[k]) best = Math.abs(cx - x) < best[0] ? [Math.abs(cx - x), cz] : best;
    return best[1];
}

const nx = (xmax - xmin) / cell + 1, nz = (zmax - zmin) / cell + 1;
const grid = [];
for (let j = 0; j < nz; j++) {
    grid.push(Array.from({ length: nx }, (_, i) => Math.round(height(xmin + i * cell, zmin + j * cell) * 10)));
}

/// Rasterdreieck wie in level.rs: [Ecke im rechten Winkel, Steigung in x, Steigung in z, tx, tz]
function triangle(x, z) {
    const fx = clamp((x - xmin) / cell, 0, nx - 1), fz = clamp((z - zmin) / cell, 0, nz - 1);
    const i = Math.min(Math.floor(fx), nx - 2), j = Math.min(Math.floor(fz), nz - 2);
    const [a, b, c, d] = [grid[j][i], grid[j][i + 1], grid[j + 1][i], grid[j + 1][i + 1]].map(v => v / 10);
    const [tx, tz] = [fx - i, fz - j];
    return tx + tz <= 1 ? [a, b - a, c - a, tx, tz] : [d, d - c, d - b, tx - 1, tz - 1];
}
const ground = (x, z) => { const [y, gx, gz, tx, tz] = triangle(x, z); return y + gx * tx + gz * tz; };
const slope = (x, z) => { const [, gx, gz] = triangle(x, z); return Math.hypot(gx, gz) / cell; };

const lines = [
    '# Letztes Signal – erzeugt von tools/make_silo.mjs, nicht von Hand ändern.',
    'look fein blender',
    'defenders all',
    'sky a9c8de 0.0021',
    `climb ${climb}`,
    `bounds ${xmin} ${xmax} ${zmin} ${zmax}`,
    `grid ${xmin} ${zmin} ${cell} ${nx} ${nz}`,
    ...grid.map(row => 'r ' + row.join(' ')),
];
const px = (xmax - xmin) / cell, pz = (zmax - zmin) / cell;
lines.push(`paint ${cell} ${px} ${pz}`);
for (let j = 0; j < pz; j++) {
    let row = '';
    for (let i = 0; i < px; i++) {
        const x = xmin + (i + 0.5) * cell, z = zmin + (j + 0.5) * cell;
        const patch = Math.sin(x * 0.31 + 2 * Math.cos(z * 0.17)) + Math.cos(z * 0.27);
        const onTrack = curves.some(c => nearest(c, x, z).d < 3.4);
        if (x > bunker.x0 && x < bunker.x1 && z > bunker.z0 && z < bunker.z1) row += 'c';
        else if (slope(x, z) > climb) row += 'r';
        else if (Math.abs(x) < 9 && z < -16 && z > -32) row += 'c';
        else if (onTrack || z > -33 && z < -16 && Math.abs(z + 24) < 3.4 && x > -34 && x < 42 || z <= -20 && z > -58 && Math.abs(x - 41) < 2.6) row += 'e';
        else row += patch > 0.5 ? 'h' : 'g';
    }
    lines.push('p ' + row);
}

// Sandsäcke als schmale Reihe halber Würfel (0,5 m, 0,9 m hoch), lückenlos entlang der längeren Seite; man springt darüber.
const SANDBAG_CUBE = 0.5;
const round2 = v => Math.round(v * 100) / 100;
const [SANDBAG, BOULDER, TREE, HUT, HEDGEHOG] = [3, 4, 18, 8, 16];
/// Alles, was die Sicht nimmt: [x0, y0, z0, x1, y1, z1]
const sightBlocks = [];
function box(x, z, sx, sz, h, mat) {
    if (mat === SANDBAG) {
        const length = Math.max(sx, sz), count = Math.max(1, Math.ceil(length / SANDBAG_CUBE));
        for (let i = 0; i < count; i++) {
            const u = (i + 0.5) * length / count - length / 2;
            lines.push(`box ${sx >= sz ? round2(x + u) : x} ${sx >= sz ? z : round2(z + u)} 0.5 0.5 0.9 ${mat}`);
        }
    } else lines.push(`box ${x} ${z} ${sx} ${sz} ${h} ${mat}`);
    const y = ground(x, z);
    sightBlocks.push([x - sx / 2, y - 1, z - sz / 2, x + sx / 2, y + h, z + sz / 2]);
}

// Bauteile mit Etagen; Nummern wie in client/scripts/level_view.gd. Alle Höhen sind Vielfache von 1/8 m.
const [STEP, SACKS, CRATE, BUNKER, PLATE, LAMP, TURF] = [3, 11, 14, 16, 17, 18, 19];
function solid(x0, y0, z0, x1, y1, z1, mat, side = '') {
    lines.push(`solid ${x0} ${y0} ${z0} ${x1} ${y1} ${z1} ${mat}${side && ' ' + side}`);
    sightBlocks.push([x0, y0, z0, x1, y1, z1]);
}
const deco = (x0, y0, z0, x1, y1, z1, mat) => lines.push(`deco ${x0} ${y0} ${z0} ${x1} ${y1} ${z1} ${mat}`);
/// Bunkerwand vom Boden bis zur Decke mit Türen [von, bis, Höhe]; `along` ist die Achse, an der sie entlangläuft.
function wall(along, from, to, a0, a1, doors = [], bottom = F, top = CEIL) {
    const piece = (u0, u1, y0, y1) => along === 'x' ? solid(u0, y0, a0, u1, y1, a1, BUNKER) : solid(a0, y0, u0, a1, y1, u1, BUNKER);
    let at = from;
    for (const [d0, d1, h] of [...doors].sort((a, b) => a[0] - b[0])) {
        if (d0 > at) piece(at, d0, bottom, top);
        piece(d0, d1, bottom + h, top);
        at = d1;
    }
    if (at < to) piece(at, to, bottom, top);
}
/// Treppe nach Norden (-z), 32 Stufen über 12 m, vom Bunkerboden aufs Dach, mit Treppenhaus darüber.
function stairs(x0, x1, z) {
    for (let i = 0; i < 32; i++) solid(x0, F, z - (i + 1) * 0.375, x1, F + (i + 1) * 0.25, z - i * 0.375, STEP);
    const [z0, z1] = [z - 12, z - 6];
    solid(x0 - 0.5, R, z0, x0, R + 2.5, z1, BUNKER);
    solid(x1, R, z0, x1 + 0.5, R + 2.5, z1, BUNKER);
    solid(x0 - 0.5, R, z1, x1 + 0.5, R + 2.5, z1 + 0.5, BUNKER);
    solid(x0 - 0.75, R + 2.5, z0 - 0.75, x1 + 0.75, R + 2.75, z1 + 0.75, PLATE);
    return [x0, z0, x1, z1];
}

/// Treppe nach Norden hinab, 40 freitragende Stufen über 15 m
function descent(x0, x1, z, top, bottom) {
    const n = (top - bottom) / 0.25;
    for (let i = 0; i < n; i++) {
        const y = top - (i + 1) * 0.25;
        solid(x0, Math.max(bottom, y - 0.5), z - (i + 1) * 0.375, x1, i === n - 1 ? y + 0.02 : y, z - i * 0.375, STEP);
    }
}
/// Geschossdecke über dem ausgehöhlten Teil mit Öffnungen [x0, z0, x1, z1]
function deck(y, holes) {
    const xs = [...new Set([-34, 34, ...holes.flatMap(h => [h[0], h[2]])])].sort((a, b) => a - b);
    for (let i = 1; i < xs.length; i++) {
        let z = -124;
        for (const h of holes.filter(h => h[0] < xs[i] && h[2] > xs[i - 1]).sort((a, b) => a[1] - b[1])) {
            solid(xs[i - 1], y - 1, z, xs[i], y, h[1], BUNKER);
            z = h[3];
        }
        solid(xs[i - 1], y - 1, z, xs[i], y, DEEP, BUNKER);
    }
}
/// Geländer um eine Treppenöffnung; der Zugang im Süden bleibt frei.
function railing([x0, z0, x1, z1], y) {
    solid(x0 - 0.25, y, z0, x0, y + 1, z1, PLATE);
    solid(x1, y, z0, x1 + 0.25, y + 1, z1, PLATE);
    solid(x0 - 0.25, y, z0 - 0.25, x1 + 0.25, y + 1, z0, PLATE);
}

lines.push('# Start vor der Westkehre mit Hubschrauberplatz');
box(-26, 72, 8, 5, 3.6, HUT);
for (const [x, z] of [[-46, 57], [-30, 55.5]]) box(x, z, 5, 1.3, 1.2, SANDBAG);
box(-43, 66, 3, 2.6, 1.9, BOULDER);

lines.push('# Deckung auf den Bahnen: In den Lücken der Felsrippen geht es von Stein zu Stein');
for (const [x, z] of [[-38, 37], [-25, 41], [-14, 35], [-2, 40], [14, 34], [25, 40], [37, 34],
    [38, 11], [25, 15], [14, 9], [1, 14], [-15, 8], [-25, 13], [-37, 8]]) box(x, z, 3, 2.6, 1.9, BOULDER);
for (const [x, z] of [[-8, 38], [19, 37], [32, 13], [-20, 11]]) box(x, z, 3.5, 1.3, 1.2, SANDBAG);

lines.push('# Westkehre und Ostkehre');
for (const [x, z, sx, sz] of [[-59, 44, 5, 1.3], [-67, 51, 1.3, 4], [54, 32, 1.3, 5], [59, 18, 5, 1.3], [67, 26, 1.3, 4]]) box(x, z, sx, sz, 1.2, SANDBAG);
for (const [x, z] of [[-63, 59], [63, 33]]) box(x, z, 3, 3, 2, BOULDER);

lines.push('# Vorplatz');
for (const x of [-28, -20, 20, 28]) box(x, -20, 1.7, 1.7, 1.3, HEDGEHOG);
for (const [x, z] of [[-18, -21.5], [18, -21.5], [-24, -26], [24, -26]]) box(x, z, 5, 1.3, 1.2, SANDBAG);
for (const [x, z] of [[-55, 5], [-61, -8], [-50, -19], [36, -21]]) box(x, z, 3, 2.6, 1.9, BOULDER);

lines.push('# Bunker: Außenmauern und Dach. Die Mauern stehen auf der Kante zum Fels.');
wall('x', -36, 36, -34, -32, [[-28, -24, 3], [-5, 5, 5], [23, 26, 3]]);
for (const x of [-36, 34]) {
    wall('z', DEEP, -34, x, x + 2);
    wall('z', bunker.z0, DEEP, x, x + 2, [], PIT);
}
wall('x', -34, 34, bunker.z0, -124, [], PIT);
solid(-34, PIT, DEEP, 34, F, DEEP + 2, BUNKER);
lines.push('# Zwei Treppen aufs Dach');
const wells = [stairs(-33.5, -31.5, -40), stairs(30, 32, -84)];
/// Dachplatte in Streifen mit Öffnungen für die Treppen
function slab(x0, x1) {
    let z = bunker.z0;
    const plate = (z0, z1) => {
        solid(x0, CEIL, z0, x1, R - 0.25, z1, BUNKER);
        solid(x0, R - 0.25, z0, x1, R, z1, TURF);
    };
    for (const [, z0, , z1] of wells.filter(w => w[0] === x0)) {
        plate(z, z0);
        z = z1;
    }
    plate(z, bunker.z1 - 2);
    solid(x0, CEIL, bunker.z1 - 2, x1, R, bunker.z1, BUNKER);
}
const cuts = [-36, ...wells.flatMap(w => [w[0], w[2]]), 36].sort((a, b) => a - b);
for (let i = 1; i < cuts.length; i++) slab(cuts[i - 1], cuts[i]);
lines.push('# Front: Pfeiler, Portale und offene Torflügel');
for (const x of [-34, -21, 17, 29]) solid(x, F, -32, x + 2, R - 1.5, -31, BUNKER);
for (const [x0, x1, h] of [[-28, -24, 3], [23, 26, 3]]) {
    solid(x0 - 0.75, F, -32, x0, F + h + 0.75, -30.75, PLATE);
    solid(x1, F, -32, x1 + 0.75, F + h + 0.75, -30.75, PLATE);
    solid(x0, F + h, -32, x1, F + h + 0.75, -30.75, PLATE);
}
for (const x of [-9.5, 5]) solid(x, F, -32, x + 4.5, F + 5, -31.5, PLATE);
lines.push('# Vordach über dem Haupttor, darunter ist man vom Dach aus nicht zu sehen');
solid(-13, F + 5.5, -32, 13, F + 6.25, -20.5, BUNKER);
for (const x of [-12.5, 11.5]) solid(x, F, -22, x + 1, F + 5.5, -21, BUNKER);

lines.push('# Räume: Halle und Leitstand in der Mitte, Generatorraum und Lager an den Seiten, dahinter Silokammer und Treppenhaus');
wall('z', -74, -34, -15, -14, [[-46, -43, 3], [-68, -65, 3]]);
wall('z', -74, -34, 14, 15, [[-50, -47, 3], [-68, -65, 3]]);
wall('x', -14, 14, -57, -56, [[-10, -7, 3], [7, 10, 3]]);
wall('x', -34, -14, -75, -74, [[-27, -24, 3]]);
wall('x', 14, 34, -75, -74, [[21, 24, 3]]);
// Fensterfront des Leitstands zur Silokammer
solid(-9, F, -75, 9, F + 1, -74, BUNKER);
solid(-9, F + 3.5, -75, 9, CEIL, -74, BUNKER);
solid(-14, F, -75, -12.5, CEIL, -74, BUNKER);
solid(12.5, F, -75, 14, CEIL, -74, BUNKER);
for (const x of [-10, 9]) solid(x, F, -75, x + 1, CEIL, -74, BUNKER);
for (const x of [-12.5, 10]) solid(x, F + 3, -75, x + 2.5, CEIL, -74, BUNKER);
wall('z', -124, -75, -18, -17, [[-82, -79, 3], [-106, -103, 3], [-119, -116, 3]]);
wall('z', -124, -75, 17, 18, [[-82, -79, 3], [-106, -103, 3], [-119, -116, 3]]);

lines.push('# Drei Ebenen um den Raketenschacht: Bunkerboden, Wartungsebene und Schachtgrund, dazwischen je drei Treppen');
const [westDown, eastDown] = [[-33, -86, -31, -80], [20, -110, 22, -104]];
const [westDeep, eastDeep] = [[-33, -110, -31, -104], [31, -86, 33, -80]];
deck(F, [SHAFT, westDown, eastDown]);
deck(MID, [SHAFT, westDeep, eastDeep]);
for (const h of [westDown, eastDown]) { railing(h, F); descent(h[0], h[2], h[3], F, MID); }
for (const h of [westDeep, eastDeep]) { railing(h, MID); descent(h[0], h[2], h[3], MID, PIT); }
descent(-8, -6, -82, F, MID);
solid(-8, MID - 0.5, -100, -6, MID, -97, STEP);
descent(6, 8, -82, MID, PIT);
for (const [y, west] of [[F, -100], [MID, -97]]) {
    solid(-8.25, y, west, -8, y + 1, -82, PLATE);
    solid(8, y, -100, 8.25, y + 1, -82, PLATE);
    solid(y === F ? -6 : -8, y, -82, y === F ? 8 : 6, y + 1, -81.75, PLATE);
    solid(-8.25, y, -100.25, 8.25, y + 1, -100, PLATE);
}
solid(-3, PIT, -94, 3, PIT + 1.75, -88, PLATE, 'c');
solid(-1.75, PIT, -92.75, 1.75, F + 1, -89.25, PLATE, 'c');
lines.push('prop morgenstern 0 -91 0');
for (const x of [-18, 17]) {
    wall('z', -124, DEEP, x, x + 1, [[-85, -80, 3], [-102, -97, 3], [-118, -114, 3]], MID, F - 1);
    wall('z', -124, DEEP, x, x + 1, [[-89, -82, 4], [-105, -98, 4], [-121, -114, 4]], PIT, MID - 1);
}
wall('x', -17, 17, -109, -108, [[-12, -9, 3], [9, 12, 3]], MID, F - 1);
for (const x of [-13, 11.5]) for (const z of [-106, -114]) solid(x, PIT, z, x + 1.5, MID - 1, z + 1.5, BUNKER);
// Darunter trennt dieselbe Wand die Silokammer vom Schacht. Beide Tore liegen außen, dahinter schließt eine Blende
// die Lücke zwischen Pfeiler und Seitenwand: Wer in der Kammer beginnt, ist vom Schacht aus nicht zu sehen.
wall('x', -17, 17, -109, -108, [[-16.5, -12.5, 4], [12.5, 16.5, 4]], PIT, MID - 1);
for (const [x0, x1] of [[-17, -13], [13, 17]]) solid(x0, PIT, -113.5, x1, MID - 1, -113, BUNKER);
// Licht über dem Durchgang zeigt aus der Kammer den Weg.
for (const x of [-10, 10]) deco(x - 1.5, MID - 1.25, -111.25, x + 1.5, MID - 1.125, -110.75, LAMP);
// Tanks, Pumpen und Schaltschränke als Deckung
for (const [x0, z0, x1, z1, h] of [[-13, -91, -11, -88, 1.25], [11, -94, 13, -91, 1.25], [-27, -92, -23, -88, 3], [-26, -114, -22, -112, 1.25], [23, -92, 27, -88, 3], [25, -112, 29, -110, 1.25],
    [-3, -105, 3, -104, 1.25], [-6, -118, -2, -115, 2.5], [2, -118, 6, -115, 2.5]]) solid(x0, MID, z0, x1, MID + h, z1, PLATE);
for (const [x0, z0, x1, z1, h] of [[-15, -92, -11, -91, 1.25], [11, -92, 15, -91, 1.25], [-28, -94, -22, -86, 4], [22, -100, 28, -92, 4], [-28, -114, -24, -112, 1.25], [23, -112, 27, -110, 1.25],
    [-5, -104, -1, -103, 1.25], [2, -108, 6, -107, 1.25], [-4, -116, 4, -115, 1.25]]) solid(x0, PIT, z0, x1, PIT + h, z1, PLATE);
for (const y of [F - 1, MID - 1]) for (const [x, z] of [[-12, -80], [12, -80], [-12, -100], [12, -100], [0, -106], [0, -119], [-25, -84], [-25, -102], [-25, -119], [25, -84], [25, -104], [25, -119]]) {
    deco(x - 1.5, y - 0.25, z - 0.25, x + 1.5, y - 0.125, z + 0.25, LAMP);
}

lines.push('# Einrichtung; der Boden liegt in Platten, damit die Deckenleuchten auf ihn wirken');
for (const [y, x0, z0, x1, z1] of [[F, -34, -74, -15, -34], [F, -14, -74, 14, -34], [F, 15, -74, 34, -34], [PIT, -34, -124, 34, DEEP]]) {
    const [n, m] = [Math.ceil((x1 - x0) / 10), Math.ceil((z1 - z0) / 10)];
    for (let i = 0; i < n; i++) for (let j = 0; j < m; j++) {
        deco(round2(x0 + (x1 - x0) * i / n), y - 0.1, round2(z0 + (z1 - z0) * j / m), round2(x0 + (x1 - x0) * (i + 1) / n), y + 0.02, round2(z0 + (z1 - z0) * (j + 1) / m), BUNKER);
    }
}
const crate = (x, z, h = 1.25) => solid(x, F, z, x + 1.25, F + h, z + 1.25, CRATE);
for (const [x0, z0, x1, z1, h] of [[-9, -44, -5, -43, 1.25], [5, -44, 9, -43, 1.25], [-2, -51, 2, -50, 1.25]]) solid(x0, F, z0, x1, F + h, z1, PLATE);
solid(-23, F, -58, -19, F + 3, -50, PLATE);
solid(-27, F, -70, -22, F + 2.5, -66, PLATE);
solid(-22, F, -42, -19, F + 1.25, -41, PLATE);
for (const [x, z, h] of [[19, -42, 2.5], [20.25, -42, 1.25], [28, -45, 2.5], [28, -46.25, 1.25], [21, -56, 1.25], [22.25, -56, 2.5], [30, -58, 2.5], [26, -66, 1.25], [19, -70, 2.5], [31, -70, 1.25]]) crate(x, z, h);
// Pulte des Leitstands
for (const [x0, z0, x1, z1] of [[-7, -72.5, -2, -71.5], [2, -72.5, 7, -71.5], [-6, -62, -2, -61], [2, -62, 6, -61]]) {
    solid(x0, F, z0, x1, F + 1, z1, PLATE);
    deco(x0 + 0.25, F + 1, z0 + 0.25, x1 - 0.25, F + 1.5, z0 + 0.375, LAMP);
}
for (const [x, z, h] of [[-32, -84, 1.25], [-30.75, -84, 2.5], [-24, -96, 2.5], [-24, -94.75, 1.25], [25, -100, 1.25], [22, -90, 2.5]]) crate(x, z, h);
for (const [x, z] of [[-13.5, -90], [13.5, -90], [-5, -112], [5, -112]]) solid(x - 1.5, F, z - 0.5, x + 1.5, F + 1.25, z + 0.5, PLATE);
for (const [x, z, w] of [[0, -39, 4], [0, -53, 4], [-8, -46, 3], [8, -46, 3], [-24, -40, 3], [-24, -62, 3], [24, -40, 3], [24, -62, 3], [-7, -65, 3], [7, -65, 3],
    [-13, -78, 3], [13, -78, 3], [-13, -98, 3], [13, -98, 3], [-26, -90, 3], [25, -90, 3], [0, -114, 3], [-26, -114, 3], [26, -114, 3]]) deco(x - w / 2, CEIL - 0.25, z - 0.25, x + w / 2, CEIL - 0.125, z + 0.25, LAMP);

lines.push('# Dach: Brüstung, Radar, Satellitenschüsseln, Schachtdeckel');
for (const [x0, x1] of [[-36, -20], [-17, -3], [3, 17], [20, 36]]) solid(x0, R, -32.5, x1, R + 0.75, -32, BUNKER);
const dish = (x, z, turn) => { solid(x - 2, R, z - 2, x + 2, R + 1, z + 2, BUNKER, 'c'); lines.push(`prop dish ${x} ${z} ${turn} ${R}`); };
dish(-22, -58, 1);
dish(20, -48, -1);
dish(-24, -92, 2);
for (const [x, z, turn] of [[-8, -50, 1], [4, -62, 3], [22, -76, 5], [-12, -72, 7]]) {
    solid(x - 0.75, R, z - 0.75, x + 0.75, R + 1, z + 0.75, BUNKER);
    lines.push(`prop satdish ${x} ${z} ${turn} ${R + 1}`);
}
solid(17.5, R, -100.5, 22.5, R + 2, -95.5, PLATE, 'c');
solid(19, R, -99, 21, R + 29, -97, PLATE, 'c');
lines.push(`prop radiomast 20 -98 0 ${R}`, `prop silolid 0 -91 0 ${R}`);
for (const [x0, z0, x1, z1] of [[-15, -42, -10, -41.25], [9, -42, 14, -41.25], [-3, -56, 2, -55.25], [10, -70, 10.75, -65], [-20, -80, -15, -79.25], [27, -62, 27.75, -57]]) solid(x0, R, z0, x1, R + 1, z1, SACKS);

lines.push('# Tannen an den Flanken, außer Reichweite');
for (let i = 0; i < 900; i++) {
    const x = xmin + 4 + (i * 61.8) % (xmax - xmin - 8), z = zmin + 4 + (i * 37.3) % (zmax - zmin - 8);
    const far = lanes(x, z).every(l => l.gap > 5), summit = rectGap(x, z, [-42, -130, 48, -32]) < 3;
    if (far && !summit && slope(x, z) < 0.9 && (Math.abs(x) > 66 || z > 74 || z < -128) && i % 3 === 0) box(+x.toFixed(1), +z.toFixed(1), 0.5, 0.5, 5, TREE);
}

lines.push('# Ziele');
// Nicht weiter südlich: Ab z 67 sieht man vom Bunkerdach über die Felsschulter.
for (const [x, z] of [[-36, 62], [-40, 58], [-32, 62], [-36, 58], [-40, 62], [-32, 58], [-28, 60.5], [-28, 57.5]]) lines.push(`spawn 0 ${x} ${z} 90`);
// Ziel, Posten [x, z, Blick, Höhe], Nachschub
const stages = [
    ['Ostkehre', 61, 25, 10, [[57, 31, 90], [52, 26, 90], [64, 20, 90], [60, 16, 90]], [[-44, 9], [-41, 11]]],
    ['Bunkertor', 0, -25, 9, [[-8, -33, 180, R, 'lookout'], [-6, -27, 180], [8, -33, 180, R, 'lookout'], [6, -27, 180], [-22, -33, 180, R, 'lookout'], [0, -30, 180]], [[-3, -48], [3, -48]]],
    ['Leitstand', 3, -65, 9, [[12, -33, 180, R, 'lookout'], [0, -68, 180], [-12, -33, 180, R, 'lookout'], [-8, -60, 180], [8, -60, 180], [4, -65, 180], [24, -33, 180, R, 'lookout']], [[-26, -96], [26, -104]]],
    ['Raketenschacht', 0, -84, 9, [[30, -33, 180, R, 'lookout'], [-5, -80, 180], [12, -88, 90, MID], [5, -80, 180], [-12, -94, -90, MID], [-12, -84, -90], [12, -96, 90], [0, -102, 180], [-12, -96, -90, F]], [[-24, -118], [24, -118]]],
];
lines.push('sections 1 2 3 4');
stages.forEach(([name, x, z, r, guards, reserve], k) => {
    lines.push(`obj ${k} ${x} ${z} ${r} ${name}`);
    for (const [gx, gz, yaw, y, post] of guards) lines.push(`guard ${k} ${gx} ${gz} ${yaw}` + (y === undefined ? '' : ` ${y}${post ? ' ' + post : ''}`));
    for (const [bx, bz] of reserve) lines.push(`botspawn ${k} ${bx} ${bz}`);
});

lines.push('# Gegenrichtung: aus der Silokammer hinunter zur Ostkehre, Nachschub der Angreifer von unten.');
for (const x of [-15, -11, -7, -3, 3, 7, 11, 15]) lines.push(`rev spawn 3 ${x} -121 180`);
[
    [[-42, 38], [-38, 41]],
    [[42, 14], [44, 11]],
    [[-32, -22], [28, -23]],
    [[-10, -45], [10, -48]],
].forEach((spots, k) => spots.forEach(([x, z]) => lines.push(`rev botspawn ${k} ${x} ${z}`)));

lines.push('# Draußen: Hubschrauber der Angreifer, Luftabwehr und MG der Verteidiger. Im Bunker nur zu Fuß.');
lines.push('vehicle 2 -13 65 90');
for (const [kind, x, z, yaw] of [[7, 55.6, 32, 90], [7, -18, -23.4, 180], [7, 18, -23.4, 180], [6, 31, -26, 180], [6, 38.8, -63, 180]]) lines.push(`botvehicle ${kind} ${x} ${z} ${yaw}`);

if (process.argv[2] === 'sicht') {
    const seen = (a, b) => {
        const d = [0, 1, 2].map(i => b[i] - a[i]), n = Math.ceil(Math.hypot(...d));
        for (let k = 1; k < n; k++) if (a[1] + d[1] * k / n < ground(a[0] + d[0] * k / n, a[2] + d[2] * k / n)) return false;
        return !sightBlocks.some(q => {
            let t0 = 0, t1 = 1;
            for (let i = 0; i < 3; i++) {
                if (Math.abs(d[i]) < 1e-9) { if (a[i] < q[i] || a[i] > q[i + 3]) return false; continue; }
                const [u, v] = [(q[i] - a[i]) / d[i], (q[i + 3] - a[i]) / d[i]];
                t0 = Math.max(t0, Math.min(u, v)); t1 = Math.min(t1, Math.max(u, v));
            }
            return t0 < t1;
        });
    };
    // Vom Boden des Dachs aus gesehen, nicht durch die eigene Brüstung
    const eyes = [-30, -22, -12, -8, 8, 12, 24, 30].map(x => [x, R + 1.6, -32.9]);
    curves.forEach((c, k) => {
        const marks = c.filter((_, i) => i % 2 === 0).map(([x, z, w]) => {
            const n = [-0.5, 0, 0.5].map(s => eyes.filter(e => seen(e, [x, ground(x, z + s * w) + 1.25, z + s * w])).length);
            return `${Math.round(x)}:${Math.max(...n)}`;
        });
        console.log(`Bahn ${k + 1}  ${marks.join(' ')}`);
    });
    for (const [name, x, z] of stages) {
        let hit = 0, all = 0;
        for (let dx = -8; dx <= 8; dx += 2) for (let dz = -8; dz <= 8; dz += 2) if (Math.hypot(dx, dz) <= 8) {
            all++;
            hit += eyes.some(e => seen(e, [x + dx, ground(x + dx, z + dz) + 1.25, z + dz]));
        }
        console.log(`${name}: ${Math.round(100 * hit / all)} % einsehbar`);
    }
}

const file = new URL('../client/level/silo.txt', import.meta.url);
writeFileSync(file, lines.join('\n') + '\n');
// Begehbare Gebäude, Kulisse und Büsche wie auf der Insel (tools/rooms.py, clutter.py, bushes.py, nur Python-Standardbibliothek)
for (const tool of ['rooms.py', 'clutter.py', 'bushes.py', 'lockers.py']) {
    execFileSync('python3', [fileURLToPath(new URL(tool, import.meta.url)), fileURLToPath(file)], { stdio: 'inherit' });
}
