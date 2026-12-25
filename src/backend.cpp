#include "backend.h"

#include <QDir>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>

#include <algorithm>

namespace {

QVariantMap faceButtons(const QString &preset) {
    if (preset == "position")
        return {{"A", "B"}, {"B", "A"}, {"X", "Y"}, {"Y", "X"}};
    if (preset == "letter")
        return {{"A", "A"}, {"B", "B"}, {"X", "X"}, {"Y", "Y"}};
    return {};
}

} // namespace

Backend::Backend(const QString &directory, QObject *parent) : QObject(parent), m_directory(directory) {
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(50);
    connect(&m_debounce, &QTimer::timeout, this, &Backend::look);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, &m_debounce, qOverload<>(&QTimer::start));
    look();
}

Backend::~Backend() {
    // Closing a socket reports it, by then to a half-gone object.
    for (const Controller &controller : std::as_const(m_controllers))
        controller.socket->disconnect(this);
}

// Connects to every socket in the service's folder. The folder is only there
// once the service has run, so until then its nearest ancestor is watched.
void Backend::look() {
    QString watched = m_directory;
    while (!QDir(watched).exists() && watched != QDir(watched).filePath(".."))
        watched = QFileInfo(watched).path();
    if (!m_watcher.directories().contains(watched)) {
        if (!m_watcher.directories().isEmpty())
            m_watcher.removePaths(m_watcher.directories());
        m_watcher.addPath(watched);
    }
    m_denied = false;
    const auto sockets = QDir(m_directory).entryInfoList({"*.sock"}, QDir::System | QDir::Files);
    for (const QFileInfo &socket : sockets)
        if (!m_controllers.contains(socket.filePath()))
            open(socket.filePath());
    emit changed();
}

void Backend::open(const QString &path) {
    auto *socket = new QLocalSocket(this);
    m_controllers[path].socket = socket;
    connect(socket, &QLocalSocket::readyRead, this, [this, path, socket] {
        while (socket->canReadLine())
            receive(path, socket->readLine());
    });
    // A socket that is gone is forgotten; the folder says when it is back.
    connect(socket, &QLocalSocket::stateChanged, this, [this, path, socket](QLocalSocket::LocalSocketState state) {
        if (state != QLocalSocket::UnconnectedState || m_controllers.value(path).socket != socket)
            return;
        m_denied = m_denied || socket->error() == QLocalSocket::SocketAccessError;
        m_controllers.remove(path);
        socket->deleteLater();
        emit changed();
    });
    socket->connectToServer(path);
}

void Backend::receive(const QString &path, const QByteArray &line) {
    const QJsonObject message = QJsonDocument::fromJson(line).object();
    if (message.contains("error")) {
        m_failed = true;
        emit changed();
        return;
    }
    if (!message.value("map").isObject() || !message.value("profiles").isObject())
        return;
    Controller &controller = m_controllers[path];
    const QStringList before = controller.pressed;
    controller.heard = true;
    controller.connected = message.value("connected").toBool();
    controller.wired = message.value("transport").toString() == "wired";
    controller.pressed = message.value("pressed").toVariant().toStringList();
    controller.battery = message.value("battery").toInt(-1);
    const QStringList now = controller.pressed;
    m_map = message.value("map").toObject().toVariantMap();
    m_original = message.value("original").toBool();
    m_profiles = message.value("profiles").toObject().toVariantMap();
    m_rumble = message.value("rumble").toInt();
    m_deadzone = message.value("deadzone").toInt();
    // Undo steps are changes to one profile's map.
    if (m_profile != message.value("profile").toString()) {
        m_profile = message.value("profile").toString();
        m_undo.clear();
        m_redo.clear();
    }
    emit changed();
    for (const QString &source : now)
        if (!before.contains(source))
            emit buttonPressed(source);
}

bool Backend::running() const {
    return std::any_of(m_controllers.begin(), m_controllers.end(), [](const Controller &c) { return c.heard; });
}

bool Backend::connected() const {
    return std::any_of(m_controllers.begin(), m_controllers.end(), [](const Controller &c) { return c.connected; });
}

bool Backend::wired() const {
    return std::any_of(m_controllers.begin(), m_controllers.end(),
                       [](const Controller &c) { return c.connected && c.wired; });
}

QStringList Backend::pressed() const {
    QStringList all;
    for (const Controller &controller : m_controllers)
        all << controller.pressed;
    all.removeDuplicates();
    return all;
}

QString Backend::preset() const {
    for (const QString &name : {QString("position"), QString("letter")}) {
        const QVariantMap faces = faceButtons(name);
        if (std::all_of(faces.keyBegin(), faces.keyEnd(),
                        [&](const QString &source) { return m_map.value(source) == faces.value(source); }))
            return name;
    }
    return {};
}

void Backend::assign(const QString &source, const QString &target) {
    if (!m_map.contains(source))
        return;
    QVariantMap map = m_map;
    map[source] = target;
    change(map);
}

void Backend::applyPreset(const QString &name) {
    QVariantMap map = m_map;
    map.insert(faceButtons(name));
    change(map);
}

void Backend::undo() {
    if (!running() || m_undo.isEmpty())
        return;
    m_redo << m_map;
    send({{"map", QJsonObject::fromVariantMap(m_undo.takeLast())}});
}

void Backend::redo() {
    if (!running() || m_redo.isEmpty())
        return;
    m_undo << m_map;
    send({{"map", QJsonObject::fromVariantMap(m_redo.takeLast())}});
}

void Backend::change(const QVariantMap &map) {
    if (!running() || map == m_map)
        return;
    m_undo << m_map;
    m_redo.clear();
    send({{"map", QJsonObject::fromVariantMap(map)}});
}

int Backend::battery() const {
    for (const Controller &controller : m_controllers)
        if (controller.connected && controller.battery >= 0)
            return controller.battery;
    return -1;
}

void Backend::setProfile(const QString &name) {
    if (running() && name != m_profile && m_profiles.contains(name))
        send({{"profile", name}});
}

void Backend::setRumble(int percent) {
    if (running() && percent != m_rumble)
        send({{"rumble", percent}});
}

void Backend::setDeadzone(int percent) {
    if (running() && percent != m_deadzone)
        send({{"deadzone", percent}});
}

bool Backend::canName(const QString &name) const {
    const QString plain = name.trimmed();
    return !plain.isEmpty() && plain.toUcs4().size() <= 24 && !m_profiles.contains(plain)
        && std::all_of(plain.begin(), plain.end(), [](QChar c) { return c.isPrint(); });
}

void Backend::addProfile(const QString &name) {
    if (!running() || !canName(name) || m_profiles.size() >= 12)
        return;
    QVariantMap profiles = m_profiles;
    profiles[name.trimmed()] = m_map;
    send({{"profiles", QJsonObject::fromVariantMap(profiles)}, {"profile", name.trimmed()}});
}

void Backend::renameProfile(const QString &name) {
    if (!running() || !canName(name))
        return;
    QVariantMap profiles = m_profiles;
    profiles[name.trimmed()] = profiles.take(m_profile);
    send({{"profiles", QJsonObject::fromVariantMap(profiles)}, {"profile", name.trimmed()}});
}

void Backend::removeProfile() {
    if (!running() || m_profiles.size() < 2)
        return;
    QVariantMap profiles = m_profiles;
    profiles.remove(m_profile);
    send({{"profiles", QJsonObject::fromVariantMap(profiles)}, {"profile", profiles.firstKey()}});
}

void Backend::testRumble() {
    if (connected())
        send({{"test", "rumble"}});
}

void Backend::setOriginal(bool original) {
    if (running() && original != m_original)
        send({{"original", original}});
}

void Backend::send(const QJsonObject &message) {
    m_failed = false;
    const QByteArray line = QJsonDocument(message).toJson(QJsonDocument::Compact) + '\n';
    for (const Controller &controller : std::as_const(m_controllers))
        controller.socket->write(line);
    emit changed();
}
