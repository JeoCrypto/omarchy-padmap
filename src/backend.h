#pragma once

#include <QFileSystemWatcher>
#include <QHash>
#include <QJsonObject>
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
    // On USB, games see the controller as it is instead of the Xbox pad.
    Q_PROPERTY(bool original READ original WRITE setOriginal NOTIFY changed)
    // Each profile is a map of its own; map is the one in use.
    Q_PROPERTY(QStringList profiles READ profiles NOTIFY changed)
    Q_PROPERTY(QString profile READ profile WRITE setProfile NOTIFY changed)
    // About how full, in percent; -1 when the controller doesn't say.
    Q_PROPERTY(int battery READ battery NOTIFY changed)
    Q_PROPERTY(int rumble READ rumble WRITE setRumble NOTIFY changed)
    Q_PROPERTY(int deadzone READ deadzone WRITE setDeadzone NOTIFY changed)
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
    bool original() const { return m_original; }
    void setOriginal(bool original);
    QStringList profiles() const { return m_profiles.keys(); }
    QString profile() const { return m_profile; }
    void setProfile(const QString &name);
    int battery() const;
    int rumble() const { return m_rumble; }
    void setRumble(int percent);
    int deadzone() const { return m_deadzone; }
    void setDeadzone(int percent);
    bool canUndo() const { return !m_undo.isEmpty(); }
    bool canRedo() const { return !m_redo.isEmpty(); }

    Q_INVOKABLE void assign(const QString &source, const QString &target);
    // "position" or "letter": how the four face buttons are matched. The
    // other buttons keep what they send.
    Q_INVOKABLE void applyPreset(const QString &name);
    // Whether a profile can be called this: not taken, and what the service takes.
    Q_INVOKABLE bool canName(const QString &name) const;
    // A new profile starts as a copy of the one in use.
    Q_INVOKABLE void addProfile(const QString &name);
    Q_INVOKABLE void renameProfile(const QString &name);
    Q_INVOKABLE void removeProfile();
    Q_INVOKABLE void testRumble();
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
        int battery = -1;
        QStringList pressed;
    };

    void look();
    void open(const QString &path);
    void receive(const QString &path, const QByteArray &line);
    void change(const QVariantMap &map);
    void send(const QJsonObject &message);

    QString m_directory;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
    QHash<QString, Controller> m_controllers;
    QVariantMap m_map, m_profiles;
    QString m_profile;
    int m_rumble = 100;
    int m_deadzone = 0;
    QList<QVariantMap> m_undo, m_redo;
    bool m_original = false;
    bool m_denied = false;
    bool m_failed = false;
};
