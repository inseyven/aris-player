// One add-on for Windows and Mac: what each computer can do, tried for real.
// The page it reads is Aris's own website.
var PAGE = "https://inseyven.github.io/aris-player/";
var es = aris.language.slice(0, 2) === "es";
function say(en, spanish) { return es ? spanish : en; }

// aris.system came with Aris 1.5.0: before that, it is undefined
function systemName() {
    return { windows: "Windows", macos: "Mac", linux: "Linux" }[aris.system]
        || say("not said (Aris before 1.5.0)", "no lo dice (Aris anterior a la 1.5.0)");
}

// the protected video this system plays: only choose here, never for the rest
function protection() {
    return aris.system === "macos" ? "FairPlay"
         : aris.system === "windows" ? "PlayReady, Widevine" : say("none", "ninguna");
}

// each check gives { id, title, text }, and one that fails never stops the others
function check(id, title, work) {
    return work().then(function (text) { return { id: id, title: title, text: text }; },
                       function (e) {
                           aris.log(id, e.message);
                           return { id: id, title: title, text: say("No: ", "No: ") + e.message };
                       });
}

function checks() {
    return Promise.all([
        check("system", say("This computer", "Este ordenador"), function () {
            return Promise.resolve(systemName() + " · Aris " + aris.arisVersion);
        }),
        check("protection", say("Protected video", "Vídeo protegido"), function () {
            return Promise.resolve(protection());
        }),
        check("http", "aris.http", function () {
            return aris.http.get(PAGE).then(function (r) {
                if (!r.ok) throw new Error(say("the website answered ", "la web respondió ") + r.status);
                return say("Yes", "Sí");
            });
        }),
        check("render", "aris.browser.render", function () {
            return aris.browser.render(PAGE, {
                waitFor: "h1",
                script: function () { return document.querySelector("h1").textContent; }
            }).then(function (r) { return say("Yes: ", "Sí: ") + "«" + r.result + "»"; });
        })
    ]);
}

// in Discover: a card for each
aris.catalog(function (q) {
    return checks().then(function (all) {
        return { metas: all.map(function (c) {
            return { id: "checkup:" + c.id, type: "movie", name: c.title + " · " + c.text };
        }) };
    });
});

aris.meta(function (q) {
    return checks().then(function (all) {
        var c = all.filter(function (x) { return "checkup:" + x.id === q.id; })[0];
        return { meta: c ? { id: q.id, type: "movie", name: c.title, description: c.text } : null };
    });
});

// and its own tab: the same, to read at a glance
aris.page(function (q) {
    return checks().then(function (all) {
        return {
            title: say("Checkup", "Comprobación"),
            subtitle: systemName(),
            sections: all.map(function (c) { return { type: "text", title: c.title, text: c.text }; })
        };
    });
});
