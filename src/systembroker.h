#pragma once

#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QVariantMap>
#include <memory>

class QDBusServiceWatcher;

class SystemBroker final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool networkAvailable READ networkAvailable NOTIFY networkChanged)
    Q_PROPERTY(bool networkConnected READ networkConnected NOTIFY networkChanged)
    Q_PROPERTY(QString networkName READ networkName NOTIFY networkChanged)
    Q_PROPERTY(bool batteryAvailable READ batteryAvailable NOTIFY powerChanged)
    Q_PROPERTY(int batteryPercent READ batteryPercent NOTIFY powerChanged)
    Q_PROPERTY(bool batteryCharging READ batteryCharging NOTIFY powerChanged)
    Q_PROPERTY(bool audioAvailable READ audioAvailable NOTIFY audioChanged)
    Q_PROPERTY(int volumePercent READ volumePercent NOTIFY audioChanged)
    Q_PROPERTY(bool muted READ muted NOTIFY audioChanged)
    Q_PROPERTY(bool bluetoothAvailable READ bluetoothAvailable NOTIFY bluetoothChanged)
    Q_PROPERTY(bool bluetoothEnabled READ bluetoothEnabled NOTIFY bluetoothChanged)
    Q_PROPERTY(bool bluetoothConnected READ bluetoothConnected NOTIFY bluetoothChanged)
    Q_PROPERTY(QString bluetoothDeviceName READ bluetoothDeviceName NOTIFY bluetoothChanged)

public:
    explicit SystemBroker(QObject *parent = nullptr);
    ~SystemBroker() override;

    bool networkAvailable() const { return m_networkAvailable; }
    bool networkConnected() const { return m_networkConnected; }
    QString networkName() const { return m_networkName; }
    bool batteryAvailable() const { return m_batteryAvailable; }
    int batteryPercent() const { return m_batteryPercent; }
    bool batteryCharging() const { return m_batteryCharging; }
    bool audioAvailable() const { return m_audioAvailable; }
    int volumePercent() const { return m_volumePercent; }
    bool muted() const { return m_muted; }
    bool bluetoothAvailable() const { return m_bluetoothAvailable; }
    bool bluetoothEnabled() const { return m_bluetoothEnabled; }
    bool bluetoothConnected() const { return m_bluetoothConnected; }
    QString bluetoothDeviceName() const { return m_bluetoothDeviceName; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE bool suspend();
    Q_INVOKABLE bool reboot();
    Q_INVOKABLE bool powerOff();
    Q_INVOKABLE void setVolumePercent(int percent);
    Q_INVOKABLE void setMuted(bool muted);
    Q_INVOKABLE void toggleMuted() { setMuted(!m_muted); }
    Q_INVOKABLE bool setBluetoothEnabled(bool enabled);

signals:
    void networkChanged();
    void powerChanged();
    void audioChanged();
    void bluetoothChanged();
    void actionFailed(const QString &message);

private slots:
    void refreshNetwork();
    void refreshPower();
    void refreshBluetooth();
    void networkPropertiesChanged(const QString &interface,
                                  const QVariantMap &changed,
                                  const QStringList &invalidated);
    void powerPropertiesChanged(const QString &interface,
                                const QVariantMap &changed,
                                const QStringList &invalidated);
    void bluetoothPropertiesChanged(const QString &interface,
                                    const QVariantMap &changed,
                                    const QStringList &invalidated);

private:
    bool requestLoginAction(const QString &method);
    void updateAudio(bool available, int percent, bool muted);

    struct AudioState;
    std::unique_ptr<AudioState> m_audio;

    QDBusServiceWatcher *m_serviceWatcher = nullptr;
    QTimer m_refreshTimer;
    bool m_networkAvailable = false;
    bool m_networkConnected = false;
    QString m_networkName;
    bool m_batteryAvailable = false;
    int m_batteryPercent = 0;
    bool m_batteryCharging = false;
    bool m_audioAvailable = false;
    int m_volumePercent = 0;
    bool m_muted = false;
    bool m_bluetoothAvailable = false;
    bool m_bluetoothEnabled = false;
    bool m_bluetoothConnected = false;
    QString m_bluetoothDeviceName;
    QString m_bluetoothAdapterPath;
};
