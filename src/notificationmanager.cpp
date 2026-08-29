#include "notificationmanager.h"

#include <QDBusConnection>
#include <QDBusVariant>

namespace {
constexpr auto notificationService = "org.freedesktop.Notifications";
constexpr auto notificationPath = "/org/freedesktop/Notifications";
constexpr uint closeExpired = 1;
constexpr uint closeDismissed = 2;
constexpr uint closeRequested = 3;
}

NotificationManager::NotificationManager(QObject *parent)
    : QAbstractListModel(parent)
{
    auto bus = QDBusConnection::sessionBus();
    const bool objectRegistered = bus.registerObject(
        QString::fromLatin1(notificationPath), this,
        QDBusConnection::ExportScriptableSlots |
            QDBusConnection::ExportScriptableSignals);
    m_available = objectRegistered &&
        bus.registerService(QString::fromLatin1(notificationService));
    if (!m_available && objectRegistered) {
        bus.unregisterObject(QString::fromLatin1(notificationPath));
    }
}

NotificationManager::~NotificationManager()
{
    if (!m_available) {
        return;
    }
    auto bus = QDBusConnection::sessionBus();
    bus.unregisterService(QString::fromLatin1(notificationService));
    bus.unregisterObject(QString::fromLatin1(notificationPath));
}

int NotificationManager::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_entries.size();
}

QVariant NotificationManager::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_entries.size()) {
        return {};
    }
    const auto &entry = m_entries.at(index.row());
    switch (role) {
    case NotificationIdRole: return entry.id;
    case AppNameRole: return entry.appName;
    case IconRole: return entry.icon;
    case SummaryRole: return entry.summary;
    case BodyRole: return entry.body;
    case UrgencyRole: return entry.urgency;
    case ActionsRole: return entry.actions;
    default: return {};
    }
}

QHash<int, QByteArray> NotificationManager::roleNames() const
{
    return {
        {NotificationIdRole, "notificationId"},
        {AppNameRole, "appName"},
        {IconRole, "appIcon"},
        {SummaryRole, "summary"},
        {BodyRole, "body"},
        {UrgencyRole, "urgency"},
        {ActionsRole, "actions"},
    };
}

uint NotificationManager::Notify(const QString &appName, uint replacesId,
                                 const QString &appIcon,
                                 const QString &summary, const QString &body,
                                 const QStringList &actions,
                                 const QVariantMap &hints, int expireTimeout)
{
    uint id = replacesId;
    int row = indexForId(replacesId);
    if (row < 0) {
        id = m_nextId++;
    }

    QVariantList actionItems;
    for (qsizetype index = 0; index + 1 < actions.size(); index += 2) {
        actionItems.append(QVariantMap {
            {QStringLiteral("key"), actions.at(index)},
            {QStringLiteral("label"), actions.at(index + 1)},
        });
    }
    QVariant urgencyValue = hints.value(QStringLiteral("urgency"));
    if (urgencyValue.canConvert<QDBusVariant>()) {
        urgencyValue = urgencyValue.value<QDBusVariant>().variant();
    }
    Entry entry {
        .id = id,
        .appName = appName.left(96),
        .icon = appIcon.left(512),
        .summary = summary.left(256),
        .body = body.left(4096),
        .urgency = urgencyValue.isValid() ? urgencyValue.toUInt() : 1,
        .actions = actionItems,
    };

    if (row >= 0) {
        m_entries[row] = entry;
        emit dataChanged(index(row), index(row));
    } else {
        row = m_entries.size();
        beginInsertRows({}, row, row);
        m_entries.append(entry);
        endInsertRows();
    }
    armExpiry(id, expireTimeout);
    return id;
}

void NotificationManager::CloseNotification(uint id)
{
    close(id, closeRequested);
}

QStringList NotificationManager::GetCapabilities() const
{
    return {QStringLiteral("actions"), QStringLiteral("body")};
}

void NotificationManager::GetServerInformation(QString &name, QString &vendor,
                                                QString &version,
                                                QString &specVersion) const
{
    name = QStringLiteral("Hyper Shell");
    vendor = QStringLiteral("Hyper");
    version = QStringLiteral("0.1.0");
    specVersion = QStringLiteral("1.2");
}

void NotificationManager::dismiss(uint id)
{
    close(id, closeDismissed);
}

void NotificationManager::invokeAction(uint id, const QString &actionKey)
{
    if (indexForId(id) < 0 || actionKey.isEmpty()) {
        return;
    }
    emit ActionInvoked(id, actionKey);
    close(id, closeDismissed);
}

int NotificationManager::indexForId(uint id) const
{
    if (id == 0) {
        return -1;
    }
    for (int index = 0; index < m_entries.size(); ++index) {
        if (m_entries.at(index).id == id) {
            return index;
        }
    }
    return -1;
}

void NotificationManager::close(uint id, uint reason)
{
    const int row = indexForId(id);
    if (row < 0) {
        return;
    }
    if (auto *timer = m_expiryTimers.take(id)) {
        timer->stop();
        timer->deleteLater();
    }
    beginRemoveRows({}, row, row);
    m_entries.removeAt(row);
    endRemoveRows();
    emit NotificationClosed(id, reason);
}

void NotificationManager::armExpiry(uint id, int expireTimeout)
{
    if (auto *existing = m_expiryTimers.take(id)) {
        existing->stop();
        existing->deleteLater();
    }
    if (expireTimeout == 0) {
        return;
    }
    const int duration = expireTimeout < 0 ? 6000 : qBound(1000, expireTimeout, 60000);
    auto *timer = new QTimer(this);
    timer->setSingleShot(true);
    connect(timer, &QTimer::timeout, this, [this, id] { close(id, closeExpired); });
    m_expiryTimers.insert(id, timer);
    timer->start(duration);
}
