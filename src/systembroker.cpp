#include "systembroker.h"

#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusPendingCall>
#include <QDBusReply>
#include <QDBusServiceWatcher>
#include <QDBusVariant>
#include <QVariantMap>
#include <QMetaObject>
#include <pulse/pulseaudio.h>

using InterfaceProperties = QMap<QString, QVariantMap>;
using ManagedObjects = QMap<QDBusObjectPath, InterfaceProperties>;
Q_DECLARE_METATYPE(InterfaceProperties)
Q_DECLARE_METATYPE(ManagedObjects)

namespace {
constexpr auto networkManagerService = "org.freedesktop.NetworkManager";
constexpr auto networkManagerPath = "/org/freedesktop/NetworkManager";
constexpr auto networkManagerInterface = "org.freedesktop.NetworkManager";
constexpr auto activeConnectionInterface = "org.freedesktop.NetworkManager.Connection.Active";
constexpr auto upowerService = "org.freedesktop.UPower";
constexpr auto upowerDisplayPath = "/org/freedesktop/UPower/devices/DisplayDevice";
constexpr auto upowerDeviceInterface = "org.freedesktop.UPower.Device";
constexpr auto propertiesInterface = "org.freedesktop.DBus.Properties";
constexpr auto loginService = "org.freedesktop.login1";
constexpr auto loginPath = "/org/freedesktop/login1";
constexpr auto loginInterface = "org.freedesktop.login1.Manager";
constexpr auto bluezService = "org.bluez";
constexpr auto bluezRootPath = "/";
constexpr auto objectManagerInterface = "org.freedesktop.DBus.ObjectManager";
constexpr auto bluezAdapterInterface = "org.bluez.Adapter1";
constexpr auto bluezDeviceInterface = "org.bluez.Device1";

QVariantMap readProperties(const QString &service, const QString &path,
                           const QString &interface)
{
    QDBusInterface properties(service, path, propertiesInterface,
                              QDBusConnection::systemBus());
    const QDBusReply<QVariantMap> reply = properties.call(QStringLiteral("GetAll"), interface);
    return reply.isValid() ? reply.value() : QVariantMap {};
}
}

struct SystemBroker::AudioState
{
    explicit AudioState(SystemBroker *systemBroker)
        : owner(systemBroker)
    {
        mainloop = pa_threaded_mainloop_new();
        if (mainloop == nullptr) {
            return;
        }
        context = pa_context_new(pa_threaded_mainloop_get_api(mainloop), "Hyper Shell");
        if (context == nullptr) {
            pa_threaded_mainloop_free(mainloop);
            mainloop = nullptr;
            return;
        }
        pa_context_set_state_callback(context, contextStateChanged, this);
        pa_context_set_subscribe_callback(context, subscriptionChanged, this);
        if (pa_context_connect(context, nullptr, PA_CONTEXT_NOFLAGS, nullptr) < 0 ||
            pa_threaded_mainloop_start(mainloop) < 0) {
            pa_context_disconnect(context);
            pa_context_unref(context);
            pa_threaded_mainloop_free(mainloop);
            context = nullptr;
            mainloop = nullptr;
        }
    }

    ~AudioState()
    {
        if (mainloop == nullptr) {
            return;
        }
        pa_threaded_mainloop_stop(mainloop);
        if (context != nullptr) {
            pa_context_disconnect(context);
            pa_context_unref(context);
        }
        pa_threaded_mainloop_free(mainloop);
    }

    static void contextStateChanged(pa_context *context, void *userdata)
    {
        auto *state = static_cast<AudioState *>(userdata);
        switch (pa_context_get_state(context)) {
        case PA_CONTEXT_READY: {
            pa_operation *subscription = pa_context_subscribe(context,
                static_cast<pa_subscription_mask_t>(PA_SUBSCRIPTION_MASK_SERVER |
                                                    PA_SUBSCRIPTION_MASK_SINK),
                nullptr, nullptr);
            if (subscription != nullptr) {
                pa_operation_unref(subscription);
            }
            state->refresh();
            break;
        }
        case PA_CONTEXT_FAILED:
        case PA_CONTEXT_TERMINATED:
            QMetaObject::invokeMethod(state->owner, [owner = state->owner] {
                owner->updateAudio(false, 0, false);
            }, Qt::QueuedConnection);
            break;
        default:
            break;
        }
    }

    static void subscriptionChanged(pa_context *, pa_subscription_event_type_t,
                                    uint32_t, void *userdata)
    {
        static_cast<AudioState *>(userdata)->refresh();
    }

    static void serverInfoReceived(pa_context *context, const pa_server_info *info,
                                   void *userdata)
    {
        auto *state = static_cast<AudioState *>(userdata);
        if (info == nullptr || info->default_sink_name == nullptr) {
            QMetaObject::invokeMethod(state->owner, [owner = state->owner] {
                owner->updateAudio(false, 0, false);
            }, Qt::QueuedConnection);
            return;
        }
        state->sinkName = info->default_sink_name;
        pa_operation *operation = pa_context_get_sink_info_by_name(
            context, info->default_sink_name, sinkInfoReceived, state);
        if (operation != nullptr) {
            pa_operation_unref(operation);
        }
    }

    static void sinkInfoReceived(pa_context *, const pa_sink_info *info, int eol,
                                 void *userdata)
    {
        if (eol != 0 || info == nullptr) {
            return;
        }
        auto *state = static_cast<AudioState *>(userdata);
        state->channels = info->volume.channels;
        const int percent = qBound(0,
            qRound(100.0 * pa_cvolume_avg(&info->volume) / PA_VOLUME_NORM), 100);
        const bool muted = info->mute != 0;
        QMetaObject::invokeMethod(state->owner,
            [owner = state->owner, percent, muted] {
                owner->updateAudio(true, percent, muted);
            }, Qt::QueuedConnection);
    }

    void refresh()
    {
        if (context == nullptr || pa_context_get_state(context) != PA_CONTEXT_READY) {
            return;
        }
        pa_operation *operation = pa_context_get_server_info(
            context, serverInfoReceived, this);
        if (operation != nullptr) {
            pa_operation_unref(operation);
        }
    }

    void setVolume(int percent)
    {
        if (mainloop == nullptr || context == nullptr) {
            return;
        }
        pa_threaded_mainloop_lock(mainloop);
        if (pa_context_get_state(context) == PA_CONTEXT_READY && !sinkName.isEmpty()) {
            pa_cvolume volume;
            pa_cvolume_set(&volume, channels > 0 ? channels : 2,
                static_cast<pa_volume_t>(PA_VOLUME_NORM * qBound(0, percent, 100) / 100));
            pa_operation *operation = pa_context_set_sink_volume_by_name(
                context, sinkName.toUtf8().constData(), &volume, nullptr, nullptr);
            if (operation != nullptr) {
                pa_operation_unref(operation);
            }
        }
        pa_threaded_mainloop_unlock(mainloop);
    }

    void setMuted(bool muted)
    {
        if (mainloop == nullptr || context == nullptr) {
            return;
        }
        pa_threaded_mainloop_lock(mainloop);
        if (pa_context_get_state(context) == PA_CONTEXT_READY && !sinkName.isEmpty()) {
            pa_operation *operation = pa_context_set_sink_mute_by_name(
                context, sinkName.toUtf8().constData(), muted, nullptr, nullptr);
            if (operation != nullptr) {
                pa_operation_unref(operation);
            }
        }
        pa_threaded_mainloop_unlock(mainloop);
    }

    SystemBroker *owner;
    pa_threaded_mainloop *mainloop = nullptr;
    pa_context *context = nullptr;
    QString sinkName;
    uint8_t channels = 2;
};

SystemBroker::SystemBroker(QObject *parent)
    : QObject(parent)
    , m_serviceWatcher(new QDBusServiceWatcher(this))
{
    qDBusRegisterMetaType<InterfaceProperties>();
    qDBusRegisterMetaType<ManagedObjects>();
    m_serviceWatcher->setConnection(QDBusConnection::systemBus());
    m_serviceWatcher->setWatchMode(QDBusServiceWatcher::WatchForOwnerChange);
    m_serviceWatcher->addWatchedService(QString::fromLatin1(networkManagerService));
    m_serviceWatcher->addWatchedService(QString::fromLatin1(upowerService));
    m_serviceWatcher->addWatchedService(QString::fromLatin1(bluezService));
    connect(m_serviceWatcher, &QDBusServiceWatcher::serviceOwnerChanged,
            this, [this] { refresh(); });

    auto systemBus = QDBusConnection::systemBus();
    systemBus.connect(QString::fromLatin1(networkManagerService),
                      QString::fromLatin1(networkManagerPath),
                      QString::fromLatin1(propertiesInterface),
                      QStringLiteral("PropertiesChanged"),
                      this, SLOT(networkPropertiesChanged(QString,QVariantMap,QStringList)));
    systemBus.connect(QString::fromLatin1(upowerService),
                      QString::fromLatin1(upowerDisplayPath),
                      QString::fromLatin1(propertiesInterface),
                      QStringLiteral("PropertiesChanged"),
                      this, SLOT(powerPropertiesChanged(QString,QVariantMap,QStringList)));
    systemBus.connect(QString::fromLatin1(bluezService), {},
                      QString::fromLatin1(propertiesInterface),
                      QStringLiteral("PropertiesChanged"), this,
                      SLOT(bluetoothPropertiesChanged(QString,QVariantMap,QStringList)));

    m_refreshTimer.setInterval(30000);
    connect(&m_refreshTimer, &QTimer::timeout, this, &SystemBroker::refresh);
    m_refreshTimer.start();
    refresh();
    m_audio = std::make_unique<AudioState>(this);
}

SystemBroker::~SystemBroker() = default;

void SystemBroker::refresh()
{
    refreshNetwork();
    refreshPower();
    refreshBluetooth();
}

void SystemBroker::networkPropertiesChanged(const QString &interface,
                                            const QVariantMap &changed,
                                            const QStringList &invalidated)
{
    Q_UNUSED(interface)
    Q_UNUSED(changed)
    Q_UNUSED(invalidated)
    refreshNetwork();
}

void SystemBroker::powerPropertiesChanged(const QString &interface,
                                          const QVariantMap &changed,
                                          const QStringList &invalidated)
{
    Q_UNUSED(interface)
    Q_UNUSED(changed)
    Q_UNUSED(invalidated)
    refreshPower();
}

void SystemBroker::bluetoothPropertiesChanged(const QString &interface,
                                              const QVariantMap &changed,
                                              const QStringList &invalidated)
{
    Q_UNUSED(interface)
    Q_UNUSED(changed)
    Q_UNUSED(invalidated)
    refreshBluetooth();
}

void SystemBroker::refreshNetwork()
{
    const auto properties = readProperties(QString::fromLatin1(networkManagerService),
                                           QString::fromLatin1(networkManagerPath),
                                           QString::fromLatin1(networkManagerInterface));
    const bool available = !properties.isEmpty();
    const uint state = properties.value(QStringLiteral("State")).toUInt();
    const bool connected = state >= 60;
    QString name;
    const auto primaryPath = properties.value(QStringLiteral("PrimaryConnection"))
                                 .value<QDBusObjectPath>().path();
    if (connected && !primaryPath.isEmpty() && primaryPath != QStringLiteral("/")) {
        name = readProperties(QString::fromLatin1(networkManagerService), primaryPath,
                              QString::fromLatin1(activeConnectionInterface))
                   .value(QStringLiteral("Id")).toString();
    }
    if (name.isEmpty()) {
        name = connected ? QStringLiteral("Connected") : QStringLiteral("Offline");
    }
    if (available == m_networkAvailable && connected == m_networkConnected &&
        name == m_networkName) {
        return;
    }
    m_networkAvailable = available;
    m_networkConnected = connected;
    m_networkName = name;
    emit networkChanged();
}

void SystemBroker::refreshPower()
{
    const auto properties = readProperties(QString::fromLatin1(upowerService),
                                           QString::fromLatin1(upowerDisplayPath),
                                           QString::fromLatin1(upowerDeviceInterface));
    const bool available = properties.value(QStringLiteral("IsPresent")).toBool() &&
                           properties.value(QStringLiteral("Type")).toUInt() == 2;
    const int percent = qBound(0,
        qRound(properties.value(QStringLiteral("Percentage")).toDouble()), 100);
    const uint state = properties.value(QStringLiteral("State")).toUInt();
    const bool charging = state == 1 || state == 4;
    if (available == m_batteryAvailable && percent == m_batteryPercent &&
        charging == m_batteryCharging) {
        return;
    }
    m_batteryAvailable = available;
    m_batteryPercent = percent;
    m_batteryCharging = charging;
    emit powerChanged();
}

void SystemBroker::refreshBluetooth()
{
    QDBusInterface manager(QString::fromLatin1(bluezService),
                           QString::fromLatin1(bluezRootPath),
                           QString::fromLatin1(objectManagerInterface),
                           QDBusConnection::systemBus());
    const QDBusReply<ManagedObjects> reply = manager.call(QStringLiteral("GetManagedObjects"));
    bool available = false;
    bool enabled = false;
    bool connected = false;
    QString deviceName;
    QString adapterPath;
    if (reply.isValid()) {
        const auto managedObjects = reply.value();
        for (auto object = managedObjects.cbegin(); object != managedObjects.cend(); ++object) {
            const auto adapter = object.value().constFind(QString::fromLatin1(bluezAdapterInterface));
            if (adapter != object.value().cend() && !available) {
                available = true;
                enabled = adapter->value(QStringLiteral("Powered")).toBool();
                adapterPath = object.key().path();
            }
            const auto device = object.value().constFind(QString::fromLatin1(bluezDeviceInterface));
            if (device != object.value().cend() &&
                device->value(QStringLiteral("Connected")).toBool() && !connected) {
                connected = true;
                deviceName = device->value(QStringLiteral("Name")).toString();
                if (deviceName.isEmpty()) {
                    deviceName = device->value(QStringLiteral("Alias")).toString();
                }
            }
        }
    }
    if (available == m_bluetoothAvailable && enabled == m_bluetoothEnabled &&
        connected == m_bluetoothConnected && deviceName == m_bluetoothDeviceName &&
        adapterPath == m_bluetoothAdapterPath) {
        return;
    }
    m_bluetoothAvailable = available;
    m_bluetoothEnabled = enabled;
    m_bluetoothConnected = connected;
    m_bluetoothDeviceName = deviceName;
    m_bluetoothAdapterPath = adapterPath;
    emit bluetoothChanged();
}

bool SystemBroker::requestLoginAction(const QString &method)
{
    QDBusInterface login(QString::fromLatin1(loginService),
                         QString::fromLatin1(loginPath),
                         QString::fromLatin1(loginInterface),
                         QDBusConnection::systemBus());
    if (!login.isValid()) {
        emit actionFailed(QStringLiteral("System session service is unavailable."));
        return false;
    }
    const QDBusReply<void> reply = login.call(method, true);
    if (!reply.isValid()) {
        emit actionFailed(reply.error().message().isEmpty()
            ? QStringLiteral("The system action was rejected.")
            : reply.error().message());
        return false;
    }
    return true;
}

bool SystemBroker::suspend() { return requestLoginAction(QStringLiteral("Suspend")); }
bool SystemBroker::reboot() { return requestLoginAction(QStringLiteral("Reboot")); }
bool SystemBroker::powerOff() { return requestLoginAction(QStringLiteral("PowerOff")); }

bool SystemBroker::setBluetoothEnabled(bool enabled)
{
    if (m_bluetoothAdapterPath.isEmpty()) {
        emit actionFailed(QStringLiteral("No Bluetooth adapter is available."));
        return false;
    }
    QDBusInterface properties(QString::fromLatin1(bluezService),
                              m_bluetoothAdapterPath,
                              QString::fromLatin1(propertiesInterface),
                              QDBusConnection::systemBus());
    const QDBusReply<void> reply = properties.call(QStringLiteral("Set"),
        QString::fromLatin1(bluezAdapterInterface), QStringLiteral("Powered"),
        QVariant::fromValue(QDBusVariant(enabled)));
    if (!reply.isValid()) {
        emit actionFailed(reply.error().message().isEmpty()
            ? QStringLiteral("Bluetooth could not be changed.")
            : reply.error().message());
        return false;
    }
    refreshBluetooth();
    return true;
}

void SystemBroker::updateAudio(bool available, int percent, bool muted)
{
    percent = qBound(0, percent, 100);
    if (available == m_audioAvailable && percent == m_volumePercent &&
        muted == m_muted) {
        return;
    }
    m_audioAvailable = available;
    m_volumePercent = percent;
    m_muted = muted;
    emit audioChanged();
}

void SystemBroker::setVolumePercent(int percent)
{
    if (m_audio != nullptr) {
        m_audio->setVolume(qBound(0, percent, 100));
    }
}

void SystemBroker::setMuted(bool muted)
{
    if (m_audio != nullptr) {
        m_audio->setMuted(muted);
    }
}
