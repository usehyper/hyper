#pragma once

#include <QAbstractListModel>
#include <QHash>
#include <QTimer>
#include <QVariantMap>

class NotificationManager final : public QAbstractListModel
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.Notifications")
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)

public:
    enum Role {
        NotificationIdRole = Qt::UserRole + 1,
        AppNameRole,
        IconRole,
        SummaryRole,
        BodyRole,
        UrgencyRole,
        ActionsRole,
    };

    explicit NotificationManager(QObject *parent = nullptr);
    ~NotificationManager() override;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    bool available() const { return m_available; }

    Q_INVOKABLE void dismiss(uint id);
    Q_INVOKABLE void invokeAction(uint id, const QString &actionKey);

public slots:
    Q_SCRIPTABLE uint Notify(const QString &appName, uint replacesId, const QString &appIcon,
                const QString &summary, const QString &body,
                const QStringList &actions, const QVariantMap &hints,
                int expireTimeout);
    Q_SCRIPTABLE void CloseNotification(uint id);
    Q_SCRIPTABLE QStringList GetCapabilities() const;
    Q_SCRIPTABLE void GetServerInformation(QString &name, QString &vendor,
                              QString &version, QString &specVersion) const;
signals:
    Q_SCRIPTABLE void ActionInvoked(uint id, const QString &actionKey);
    Q_SCRIPTABLE void NotificationClosed(uint id, uint reason);
    void availableChanged();

private:
    struct Entry {
        uint id = 0;
        QString appName;
        QString icon;
        QString summary;
        QString body;
        uint urgency = 1;
        QVariantList actions;
    };

    int indexForId(uint id) const;
    void close(uint id, uint reason);
    void armExpiry(uint id, int expireTimeout);

    QList<Entry> m_entries;
    QHash<uint, QTimer *> m_expiryTimers;
    uint m_nextId = 1;
    bool m_available = false;
};
