#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QTemporaryDir>
#include <QtTest>

#include <memory>

#include "backend.h"
#include "theme.h"
#include "translator.h"

namespace {

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

// The window's item with this objectName. What a Repeater, ListView or Loader
// makes isn't a QObject child of the window, so findChild never finds it; walk
// the items instead. Popups aren't items: find those with findChild.
QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

// A hyprctl that answers with response.json beside it and counts its calls.
QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, "#!/bin/bash\necho >> '" + directory.toUtf8() + "/calls'\ncat '" + directory.toUtf8()
                       + "/response.json'\n");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

// The placeholders in a text, sorted: %1 to %99, and the count (%n, %Ln).
QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

// Every text the sources hand to qsTr() or tr(), and whether a call passes it
// a count. It walks the code a token at a time, so a string never hides a
// comment or the other way round, C++'s adjacent literals join, and QML's
// single quotes count. A text that isn't a literal can't be in a catalog.
QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    for (const QFileInfo &info : QDir(folder).entryInfoList({"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                // The arguments after the text, to the call's closing parenthesis.
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

// The service's side of the socket: it keeps a map and echoes every change.
class FakeService {
public:
    explicit FakeService(const QString &path) {
        for (const char *source : {"L", "R", "ZL", "ZR", "Minus", "Plus", "Home", "LStick", "RStick", "Up", "Down",
                                   "Left", "Right", "Capture", "C", "GL", "GR"})
            m_map[source] = "";
        m_map["A"] = "B";
        m_map["B"] = "A";
        m_map["X"] = "Y";
        m_map["Y"] = "X";
        m_profiles["Default"] = m_map;
        QObject::connect(&m_server, &QLocalServer::newConnection, &m_server, [this] {
            m_client = m_server.nextPendingConnection();
            QObject::connect(m_client, &QLocalSocket::readyRead, &m_server, [this] {
                while (m_client->canReadLine()) {
                    const QJsonObject message = QJsonDocument::fromJson(m_client->readLine()).object();
                    if (message.contains("test")) {
                        ++tests;
                        continue;
                    }
                    m_profiles = message.value("profiles").toObject(m_profiles);
                    m_profile = message.value("profile").toString(m_profile);
                    m_map = message.value("map").toObject(m_profiles.value(m_profile).toObject());
                    m_profiles[m_profile] = m_map;
                    m_rumble = message.value("rumble").toInt(m_rumble);
                    m_deadzone = message.value("deadzone").toInt(m_deadzone);
                    m_original = message.value("original").toBool(m_original);
                    tell();
                }
            });
            tell();
        });
        m_server.listen(path);
    }

    void set(bool connected, const QStringList &pressed) {
        m_connected = connected;
        m_pressed = pressed;
        tell();
    }
    int tests = 0;
    void send(const QByteArray &line) {
        m_client->write(line);
        m_client->flush();
    }

private:
    void tell() {
        send(QJsonDocument(QJsonObject{{"transport", "wireless"},
                                       {"connected", m_connected},
                                       {"pressed", QJsonArray::fromStringList(m_pressed)},
                                       {"map", m_map},
                                       {"profiles", m_profiles},
                                       {"profile", m_profile},
                                       {"rumble", m_rumble},
                                       {"deadzone", m_deadzone},
                                       {"battery", m_connected ? QJsonValue(65) : QJsonValue()},
                                       {"original", m_original}})
                 .toJson(QJsonDocument::Compact)
             + '\n');
    }

    QLocalServer m_server;
    QLocalSocket *m_client = nullptr;
    QJsonObject m_map, m_profiles;
    QString m_profile = "Default";
    int m_rumble = 100;
    int m_deadzone = 0;
    QStringList m_pressed;
    bool m_connected = false;
    bool m_original = false;
};

} // namespace

class PadmapTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QQuickStyle::setStyle("Material"); }

    void backendWaitsForTheService() {
        QTemporaryDir dir;
        Backend backend(dir.path() + "/service");
        QVERIFY(!backend.running());
        QVERIFY(QDir(dir.path()).mkpath("service"));
        FakeService service(dir.path() + "/service/wireless.sock");
        QTRY_VERIFY(backend.running());
        QVERIFY(!backend.connected());
    }

    void backendChangesUndoesAndRedoes() {
        QTemporaryDir dir;
        FakeService service(dir.path() + "/wireless.sock");
        Backend backend(dir.path());
        QTRY_VERIFY(backend.running());
        QCOMPARE(backend.preset(), QString("position"));
        backend.assign("GL", "RB");
        QTRY_COMPARE(backend.map().value("GL").toString(), QString("RB"));
        backend.applyPreset("letter");
        QTRY_COMPARE(backend.preset(), QString("letter"));
        // A preset leaves the other buttons alone.
        QCOMPARE(backend.map().value("GL").toString(), QString("RB"));
        backend.undo();
        QTRY_COMPARE(backend.preset(), QString("position"));
        backend.undo();
        QTRY_COMPARE(backend.map().value("GL").toString(), QString());
        QVERIFY(!backend.canUndo());
        backend.redo();
        QTRY_COMPARE(backend.map().value("GL").toString(), QString("RB"));
        // Choosing what is already there is not a change to undo.
        backend.assign("GL", "RB");
        backend.undo();
        QVERIFY(!backend.canUndo());
    }

    void backendKeepsProfiles() {
        QTemporaryDir dir;
        FakeService service(dir.path() + "/wireless.sock");
        Backend backend(dir.path());
        QTRY_VERIFY(backend.running());
        QCOMPARE(backend.battery(), -1);
        for (const QString &bad : {QString(), QString("  "), QString("Default"), QString("a\nb"), QString(25, 'x')})
            QVERIFY2(!backend.canName(bad), qPrintable(bad));
        backend.addProfile(" Forza ");
        QTRY_COMPARE(backend.profile(), QString("Forza"));
        backend.assign("GL", "RB");
        QTRY_COMPARE(backend.map().value("GL").toString(), QString("RB"));
        backend.setProfile("Default");
        QTRY_COMPARE(backend.map().value("GL").toString(), QString());
        // Undo never reaches into another profile.
        QVERIFY(!backend.canUndo());
        backend.setProfile("Forza");
        QTRY_COMPARE(backend.map().value("GL").toString(), QString("RB"));
        backend.renameProfile("Racing");
        QTRY_COMPARE(backend.profiles(), QStringList({"Default", "Racing"}));
        QCOMPARE(backend.map().value("GL").toString(), QString("RB"));
        backend.removeProfile();
        QTRY_COMPARE(backend.profiles(), QStringList("Default"));
        backend.removeProfile(); // the last one stays
        backend.setRumble(50);
        backend.setDeadzone(8);
        QTRY_COMPARE(backend.deadzone(), 8);
        QCOMPARE(backend.rumble(), 50);
        QCOMPARE(backend.profiles(), QStringList("Default"));
        service.set(true, {});
        QTRY_COMPARE(backend.battery(), 65);
        backend.testRumble();
        QTRY_COMPARE(service.tests, 1);
    }

    void backendReportsPressesAndProblems() {
        QTemporaryDir dir;
        FakeService service(dir.path() + "/event5.sock");
        Backend backend(dir.path());
        QTRY_VERIFY(backend.running());
        QSignalSpy presses(&backend, &Backend::buttonPressed);
        service.set(true, {"ZR"});
        QTRY_COMPARE(presses.count(), 1);
        QCOMPARE(presses.first().first().toString(), QString("ZR"));
        QVERIFY(backend.connected());
        service.send("{\"error\": \"disk full\"}\n");
        QTRY_VERIFY(backend.failed());
    }

    void backendFollowsARestartedService() {
        QTemporaryDir dir;
        const QString path = dir.path() + "/wireless.sock";
        auto service = std::make_unique<FakeService>(path);
        Backend backend(dir.path());
        QTRY_VERIFY(backend.running());
        service.reset();
        QTRY_VERIFY(!backend.running());
        service = std::make_unique<FakeService>(path);
        QTRY_VERIFY(backend.running());
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        // The fake Hyprland lives outside the theme directory, whose changes
        // the Theme also follows.
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        // Once on start, and once more when the event socket connects.
        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        // Events arrive in pieces; only a whole configreloaded line counts.
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        // Before the first pick there is no ~/.config/omarchy to watch.
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        // An untranslated counted string falls back to English, with English rules.
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void englishCatalogListsEveryString() {
        // en.json is what translators work from: every text the sources
        // translate is in it, as itself or, when counted, as its English
        // plural forms, and nothing else is.
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        // Every catalog translates all of en.json and nothing else, with the same
        // placeholders, and a counted string has every form its language uses.
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (!QFile::exists(":/i18n/" + file.fileName()))
                problems << code + ": not in resources.qrc";
            if (catalog.size() != english.size())
                problems << code + ": not every string is translated";
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            // Some languages reach a form only at a million ("many" in French).
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    // A form other than "other" may say its number in words.
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void windowLoadsAndAnswersTheKeyboard() {
        // A temp language and theme, so the test never depends on the desktop's.
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        QVERIFY(QDir(dir.path()).mkpath("service"));
        Backend backend(dir.path() + "/service");

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        // Without the service the window says so, and maps nothing.
        auto *root = window->contentItem();
        QVERIFY(item(root, "stopped")->isVisible());
        QVERIFY(!item(root, "mapper")->isVisible());
        FakeService service(dir.path() + "/service/wireless.sock");
        QTRY_VERIFY(item(root, "mapper")->isVisible());
        QVERIFY(!item(root, "stopped")->isVisible());

        auto click = [&](const QString &name) {
            auto *target = item(root, name);
            QVERIFY2(target, qPrintable(name));
            QTest::mouseClick(window, Qt::LeftButton, {},
                              target->mapToScene(QPointF(target->width() / 2, target->height() / 2)).toPoint());
        };

        // Pressing a button on the controller lights and picks it.
        service.set(true, {"GL"});
        auto *name = item(root, "selectedName");
        QTRY_COMPARE(name->property("text").toString(), QString("GL, on the back"));
        QVERIFY(item(root, "pad-GL")->property("held").toBool());
        QCOMPARE(item(root, "status")->property("text").toString(), QString("Connected over Bluetooth"));

        // Then a click says what it sends, and the drawing shows it.
        click("target-RB");
        QTRY_COMPARE(item(root, "pad-GL")->property("sends").toString(), QString("RB"));
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(item(root, "pad-GL")->property("sends").toString(), QString());

        click("pad-B");
        QCOMPARE(name->property("text").toString(), QString("B"));
        QTest::keyClick(window, Qt::Key_Right);
        QTRY_COMPARE(backend.map().value("B").toString(), QString("B"));
        QTest::keyClick(window, Qt::Key_P);
        QTRY_COMPARE(backend.map().value("B").toString(), QString("A"));
        QTest::keyClick(window, Qt::Key_Down);
        QCOMPARE(name->property("text").toString(), QString("Right stick click"));

        // The original controller is one click away, and says what it costs.
        QVERIFY(!item(root, "originalNote")->isVisible());
        click("original");
        QTRY_VERIFY(item(root, "originalNote")->isVisible());
        QCOMPARE(backend.map().value("B").toString(), QString("A"));
        QTest::keyClick(window, Qt::Key_U);
        QTRY_VERIFY(!backend.original());

        // The caption reads on the accent: black on the fallback yellow.
        auto *button = item(root, "position");
        QCOMPARE(button->property("contentItem").value<QQuickItem *>()->property("color").value<QColor>(),
                 theme.accentForeground());

        // Letters typed into a profile's name are not shortcuts.
        auto *naming = window->findChild<QObject *>("naming");
        QTest::keyClick(window, Qt::Key_N);
        QTRY_VERIFY(naming->property("opened").toBool());
        for (const char letter : QByteArray("Up L1"))
            QTest::keyClick(window, letter);
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_COMPARE(backend.profile(), QString("Up L1"));
        QTRY_VERIFY(!naming->property("visible").toBool());
        QCOMPARE(backend.map().value("B").toString(), QString("A"));
        QTest::keyClick(window, Qt::Key_1);
        QTRY_COMPARE(backend.profile(), QString("Default"));
        QTest::keyClick(window, Qt::Key_2);
        QTRY_COMPARE(backend.profile(), QString("Up L1"));

        // Removing one asks first, and Escape keeps it.
        auto *removing = window->findChild<QObject *>("removing");
        QTest::keyClick(window, Qt::Key_Delete);
        QTRY_VERIFY(removing->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!removing->property("visible").toBool());
        QCOMPARE(backend.profiles().size(), 2);
        QTest::keyClick(window, Qt::Key_Delete);
        QTRY_VERIFY(removing->property("opened").toBool());
        QMetaObject::invokeMethod(removing->findChild<QObject *>("confirmRemove"), "clicked");
        QTRY_COMPARE(backend.profiles(), QStringList("Default"));
        QTRY_VERIFY(!removing->property("visible").toBool());

        auto *help = window->findChild<QObject *>("help");
        QTest::keyClick(window, '?');
        QTRY_VERIFY(help->property("opened").toBool());
        // A Material popup animates out: `opened` drops at once, `visible` after.
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(PadmapTests)
#include "padmap_tests.moc"
