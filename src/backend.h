#pragma once

#include <QFileSystemWatcher>
#include <QHash>
#include <QLocalSocket>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QVariantMap>

// Talks to the controller service. The service owns the map: a change is sent
// to it, and shows here once the service says it is in effect. There is one
// socket for Bluetooth and one per controller on USB.
class Backend : public QObject {
    Q_OBJECT
    // The service answers; connected, that a controller is there too.
    Q_PROPERTY(bool running READ running NOTIFY changed)
    Q_PROPERTY(bool connected READ connected NOTIFY changed)
    Q_PROPERTY(bool wired READ wired NOTIFY changed)
    Q_PROPERTY(bool denied READ denied NOTIFY changed)
    Q_PROPERTY(bool failed READ failed NOTIFY changed)
    Q_PROPERTY(QStringList pressed READ pressed NOTIFY changed)
    // Controller button to Xbox button, or "" for one that does nothing.
    Q_PROPERTY(QVariantMap map READ map NOTIFY changed)
    Q_PROPERTY(QString preset READ preset NOTIFY changed)
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY changed)
    Q_PROPERTY(bool canRedo READ canRedo NOTIFY changed)

public:
    // Tests pass a temp directory.
    explicit Backend(const QString &directory = "/run/switch2-xpad", QObject *parent = nullptr);
    ~Backend() override;

    bool running() const;
    bool connected() const;
    bool wired() const;
    bool denied() const { return m_denied && !running(); }
    bool failed() const { return m_failed; }
    QStringList pressed() const;
    QVariantMap map() const { return m_map; }
    QString preset() const;
    bool canUndo() const { return !m_undo.isEmpty(); }
    bool canRedo() const { return !m_redo.isEmpty(); }

    Q_INVOKABLE void assign(const QString &source, const QString &target);
    // "position" or "letter": how the four face buttons are matched. The
    // other buttons keep what they send.
    Q_INVOKABLE void applyPreset(const QString &name);
    Q_INVOKABLE void undo();
    Q_INVOKABLE void redo();

signals:
    void changed();
    void buttonPressed(const QString &source);

private:
    struct Controller {
        QLocalSocket *socket = nullptr;
        bool heard = false;
        bool connected = false;
        bool wired = false;
        QStringList pressed;
    };

    void look();
    void open(const QString &path);
    void receive(const QString &path, const QByteArray &line);
    void change(const QVariantMap &map);
    void send(const QVariantMap &map);

    QString m_directory;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
    QHash<QString, Controller> m_controllers;
    QVariantMap m_map;
    QList<QVariantMap> m_undo, m_redo;
    bool m_denied = false;
    bool m_failed = false;
};
