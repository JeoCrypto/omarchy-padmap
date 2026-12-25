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
    if (!message.value("map").isObject())
        return;
    Controller &controller = m_controllers[path];
    const QStringList before = controller.pressed;
    controller.heard = true;
    controller.connected = message.value("connected").toBool();
    controller.wired = message.value("transport").toString() == "wired";
    controller.pressed = message.value("pressed").toVariant().toStringList();
    const QStringList now = controller.pressed;
    m_map = message.value("map").toObject().toVariantMap();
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
    send(m_undo.takeLast());
}

void Backend::redo() {
    if (!running() || m_redo.isEmpty())
        return;
    m_undo << m_map;
    send(m_redo.takeLast());
}

void Backend::change(const QVariantMap &map) {
    if (!running() || map == m_map)
        return;
    m_undo << m_map;
    m_redo.clear();
    send(map);
}

void Backend::send(const QVariantMap &map) {
    m_failed = false;
    const QByteArray line = QJsonDocument(QJsonObject{{"map", QJsonObject::fromVariantMap(map)}})
                                .toJson(QJsonDocument::Compact) + '\n';
    for (const Controller &controller : std::as_const(m_controllers))
        controller.socket->write(line);
    emit changed();
}
