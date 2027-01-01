let text = `<div id=\"topbar\"><link rel=\"stylesheet\" type=\"text/css\" href=\"style.css\" />
<a href="main.html${typeof gfGroup === 'undefined' ? '' : '#' + encodeURIComponent(gfGroup)}"><img align=left style="margin-right:5px;padding:0px;height:50px;width:200px;"
src="https://raw.githubusercontent.com/WizzardSK/gameflix/master/art/logos/${location.pathname.split('/').pop().replace(/\.html?$/, '')}.svg"></a>
<input type=\"text\" id=\"filterInput\" placeholder=\"Filter...\">
<input type=\"radio\" name=\"thumbtype\" id=\"Snaps\" value=\"Snaps\" checked onclick=\"processImages('snaps')\"><label for=\"Snaps\">Snaps</label>
<input type=\"radio\" name=\"thumbtype\" id=\"Titles\" value=\"Titles\" onclick=\"processImages('titles')\"><label for=\"Titles\">Titles</label>
<input type=\"radio\" name=\"thumbtype\" id=\"Boxarts\" value=\"Boxarts\" onclick=\"processImages('boxarts')\"><label for=\"Boxarts\">Boxarts</label>
<input type=\"radio\" name=\"thumbtype\" id=\"Logos\" value=\"Logos\" onclick=\"processImages('logos')\"><label for=\"Logos\">Logos</label>
<input type=\"radio\" name=\"size\" id=\"80px\" value=\"80px\" onclick=\"changeSize(80)\"><label for=\"80px\">80px</label>
<input type=\"radio\" name=\"size\" id=\"120px\" value=\"120px\" onclick=\"changeSize(120)\"><label for=\"120px\">120px</label>
<input type=\"radio\" name=\"size\" id=\"160px\" value=\"160px\" onclick=\"changeSize(160)\" checked><label for=\"160px\">160px</label>
<input type=\"radio\" name=\"size\" id=\"240px\" value=\"240px\" onclick=\"changeSize(240)\"><label for=\"240px\">240px</label>
<input type=\"radio\" name=\"size\" id=\"320px\" value=\"320px\" onclick=\"changeSize(320)\"><label for=\"320px\">320px</label>
<br />
<span id=\"pocet\"></span>
<input type=\"checkbox\" id=\"showHideProto\" checked><label for=\"showHideProto\">Proto</label>
<input type=\"checkbox\" id=\"showHideProgram\" checked><label for=\"showHideProgram\">Program</label>
<input type=\"checkbox\" id=\"showHideAlfa\" checked><label for=\"showHideAlfa\">Alpha</label>
<input type=\"checkbox\" id=\"showHideBeta\" checked><label for=\"showHideBeta\">Beta</label>
<input type=\"checkbox\" id=\"showHidePrerelease\" checked><label for=\"showHidePrerelease\">Pre</label>
<input type=\"checkbox\" id=\"showHideDemo\" checked><label for=\"showHideDemo\">Demo</label>
<input type=\"checkbox\" id=\"showHideAftermarket\" checked><label for=\"showHideAftermarket\">After</label>
<input type=\"checkbox\" id=\"showHideUnl\" checked><label for=\"showHideUnl\">Unl</label>
<input type=\"checkbox\" id=\"showHideAlt\" checked><label for=\"showHideAlt\">Alt</label>
<input type=\"checkbox\" id=\"showHidePirate\" checked><label for=\"showHidePirate\">Pirate</label>
<input type=\"checkbox\" id=\"showHideBrackets\" checked><label for=\"showHideBrackets\">[a][b]</label>
<input type=\"checkbox\" id=\"showHideDisk\" checked><label for=\"showHideDisk\">[disk2]</label>
<div id="navlinks"></div></div>`;

document.write(text);

// Install instructions when a click starts nothing (no launcher)
document.write('<script src="launcher-help.js"></script>');

var _bgPlatform;
function bgImage(platform) {
    if (_bgPlatform !== platform) {
        _bgPlatform = platform;
        document.write(`<style> figure { background-image: url('https://raw.githubusercontent.com/WizzardSK/gameflix/master/art/consoles/${platform}.png'); } </style>`);
    }
}

// Game lists are not written into the page as HTML. A platform like C64 has
// over 260,000 games, and a million-plus DOM nodes take the browser a minute to
// build. Each generate*Links() call instead registers its list here with a
// caption per game (for the filter) and a function that builds one game's
// markup; script.js creates markup only for the rows on screen.
var gfLists = [];

// Thumbnail set for generateFileLinks: _Snaps, _Titles, _Boxarts or _Logos
// (switched by processImages() in script.js).
var gfThumbType = '_Snaps';

function addFigureList(names, parse, render) {
    var captions = new Array(names.length);
    for (var i = 0; i < names.length; i++) captions[i] = parse(names[i]).nazov.toLowerCase();
    document.write('<div class="figureList" data-list="' + gfLists.length + '"></div>');
    gfLists.push({ captions: captions, render: function (i) { return render(parse(names[i]), i); } });
}

// The name on one line (all of it on hover) and, under it, the game's size
// where the list has one (fileSizes, written by generate.sh beside fileNames)
// Lexaloffle titles are plain text (lexaloffle.py decodes them): <, & and quotes escaped for the markup
function escHtml(t) { return t.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;'); }

function figureHtml(href, img, alt, caption, attrs, size) {
    return `<a href="${href}" target="main"${attrs || ''}><figure><img loading="lazy" src="${img}" alt="${alt}"><figcaption><span class="gname">${caption}</span>${size ? `<span class="gsize">${size}</span>` : ''}</figcaption></figure></a>`;
}

// One section's sizes, "|"-separated in the order of its fileNames; taken
// and cleared, so a section without them shows none
function takeFileSizes() {
    var sizes = typeof fileSizes === 'string' && fileSizes ? fileSizes.split('|') : null;
    fileSizes = undefined;
    return sizes;
}

// TIC-80 carts are played locally, in tic80_libretro, not on tic80.com: the
// site sends X-Frame-Options: SAMEORIGIN, so its player can never load in the
// "main" frame gameflix is built out of. The cart itself is fetched straight
// from tic80.com, which serves /cart/<hash>/<anything>.tic - so the play://
// path carries the hash as its folder and the cart's own file name as the ROM,
// and launch.tsv maps /TIC-80/ to https://tic80.com/cart/.
function generateTicLinks(romPath, imagePath) {
    var headers = document.querySelectorAll('.section-header');
    var foldername = headers.length ? headers[headers.length - 1].id : '';
    var base = encodeURI('play:///TIC-80/' + foldername);
    addFigureList(fileNames, function (fileName) {
        var [id, hash, nazov, subor] = fileName.split('\t');
        return { hash: hash, nazov: nazov, subor: subor };
    }, function (g) {
        // RetroArch picks the core by extension, and tic80.com has carts whose
        // file name carries none, so the name is only ever a label here - the
        // hash in the path is what identifies the cart.
        var rom = g.subor || g.hash;
        if (!/\.tic$/i.test(rom)) rom += '.tic';
        return figureHtml(`${base}/${g.hash}/${encodeURIComponent(rom)}`, `https://tic80.com/cart/${g.hash}/cover.gif`, g.nazov, g.nazov, ' rel="noreferrer"');
    });
}

function generateWasmLinks(romPath, imagePath) {
    romPath = romPath.replace("roms/WASM-4", "https://wasm4.org/play");
    addFigureList(fileNames, function (fileName) {
        var [subor, nazov] = fileName.split('\t');
        return { subor: subor, nazov: nazov };
    }, function (g) {
        return figureHtml(`${romPath}/${encodeURIComponent(g.subor)}`, `https://wasm4.org/carts/${g.subor}.png`, g.nazov, g.nazov);
    });
}

function generateLrNXLinks(romPath, imagePath) {
    romPath = romPath.replace("roms/LowresNX", "https://lowresnx.inutilis.com/topic.php?id=");
    addFigureList(fileNames, function (fileName) {
        var [subor, obrazok, nazov, id] = fileName.split('\t');
        return { obrazok: obrazok, nazov: nazov, id: id };
    }, function (g) {
        return figureHtml(`${romPath}${encodeURIComponent(g.id)}`, `https://lowresnx.inutilis.com/uploads/${g.obrazok}`, g.nazov, g.nazov);
    });
}

function generatePicoLinks(romPath, imagePath) {
    addFigureList(fileNames, function (fileName) {
        var [id, nazov, kart] = fileName.split('\t');
        return { nazov: nazov, kart: kart };
    }, function (g) {
        var screen = /^\d/.test(g.kart) ? "pico" + g.kart.replace(/\.p8\.png$/, '.png') : g.kart.replace(/^(.*)\.p8\.png$/, 'pico8_$1.png');
        var cart = g.kart.replace(/\.p8.png$/, "");
        return figureHtml(`https://www.lexaloffle.com/bbs/?pid=${cart}#p`, `https://www.lexaloffle.com/bbs/thumbs/${screen}`, escHtml(g.nazov), escHtml(g.nazov));
    });
}

function generateVoxLinks(romPath, imagePath) {
    addFigureList(fileNames, function (fileName) {
        var [id, nazov, kart] = fileName.split('\t');
        return { nazov: nazov, kart: kart };
    }, function (g) {
        var screen = g.kart.replace(/^(.*)\.vx\.png$/, 'vox_$1.png').replace(/^cpost/, "vox");
        var cart = g.kart.replace(/^cpost/, "").replace(/\.png$/, "");
        return figureHtml(`https://www.lexaloffle.com/bbs/?pid=${cart}#p`, `https://www.lexaloffle.com/bbs/thumbs/${screen}`, escHtml(g.nazov), escHtml(g.nazov));
    });
}

function generateFileLinks(romPath, imagePath) {
    var wrapInJavatari = false;
    var platform = location.pathname.split('/').pop().replace(/\.html?$/, '');
    var headers = document.querySelectorAll('.section-header');
    var foldername = headers.length ? headers[headers.length - 1].id : '';
    romPath = 'play:///' + platform + '/' + foldername;
    var encodedPath = encodeURI(romPath);
    var sizes = takeFileSizes();
    addFigureList(fileNames, function (fileName) {
        var subor = fileName.includes("\t") ? fileName.split("\t")[0] : fileName;
        // a game in its own folder inside the archive ("Game (1986)/Game
        // (1986).bin") is shown by its file's name, without the folder
        var nazov = fileName.includes("\t") ? fileName.split("\t")[1] : fileName.replace(/\.[^.]+$/, "").replace(/^.*\//, "");
        // a third field names the thumbnail where it is not the file's own
        // name (Lindbergh, Chihiro: the snap of the MAME set, generate.sh);
        // "repo/name" takes it from another snap repo (VGMPlay: a console
        // soundtrack's game, scripts/vgmplay_snaps.py)
        var obrazok = fileName.split("\t")[2] || "";
        return { subor: subor, nazov: nazov, obrazok: obrazok };
    }, function (g, i) {
        var nameWithoutExt = g.subor.includes(".") ? g.subor.slice(0, g.subor.lastIndexOf(".")) : g.subor;
        var nameWithoutBrackets = g.obrazok || nameWithoutExt.replace(/^([^)]*\([^)]*\)).*$/, "$1");
        // a subfolder without a "(year)" to cut at ("Dir/Game.dsk") would leave
        // a slash in the snap name: take the file's own name instead
        if (!g.obrazok && nameWithoutBrackets.includes("/"))
            nameWithoutBrackets = nameWithoutBrackets.slice(nameWithoutBrackets.lastIndexOf("/") + 1).replace(/^([^)]*\([^)]*\)).*$/, "$1");
        var snapRepo = imagePath;
        var slash = nameWithoutBrackets.indexOf("/");
        if (g.obrazok && slash > 0) {
            snapRepo = nameWithoutBrackets.slice(0, slash);
            nameWithoutBrackets = nameWithoutBrackets.slice(slash + 1);
        }
        var fileUrl = `${encodedPath}/${encodeURIComponent(g.subor)}`;
        // the launchers show the size from the fragment while the game downloads (archive.org sends none for a file inside a zip)
        var href = wrapInJavatari ? `https://javatari.org/?rom=${encodeURIComponent(fileUrl)}` : fileUrl + (sizes && sizes[i] ? '#' + encodeURIComponent(sizes[i]) : '');
        return figureHtml(href, `https://raw.githubusercontent.com/WizzardSK/${snapRepo.replace(/[^\w.-]/g, "-")}/master/Named${gfThumbType}/${encodeURIComponent(nameWithoutBrackets)}.png`, nameWithoutExt, g.nazov, ' rel="noreferrer"', sizes && sizes[i]);
    });
}
