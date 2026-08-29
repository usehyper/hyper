#include "notificationmanager.h"

#include <QSignalSpy>
#include <QTest>

class NotificationManagerTest final : public QObject
{
    Q_OBJECT

private slots:
    void replacementAndAction();
    void expirationAndCloseReason();
};

void NotificationManagerTest::replacementAndAction()
{
    NotificationManager manager;
    QSignalSpy actionSpy(&manager, &NotificationManager::ActionInvoked);
    QSignalSpy closeSpy(&manager, &NotificationManager::NotificationClosed);

    const uint id = manager.Notify(QStringLiteral("Test"), 0, {},
        QStringLiteral("First"), QStringLiteral("Body"),
        {QStringLiteral("open"), QStringLiteral("Open")}, {}, 0);
    QCOMPARE(manager.rowCount(), 1);
    QCOMPARE(manager.data(manager.index(0), NotificationManager::SummaryRole).toString(),
             QStringLiteral("First"));

    QCOMPARE(manager.Notify(QStringLiteral("Test"), id, {},
        QStringLiteral("Replacement"), {}, {}, {}, 0), id);
    QCOMPARE(manager.rowCount(), 1);
    QCOMPARE(manager.data(manager.index(0), NotificationManager::SummaryRole).toString(),
             QStringLiteral("Replacement"));

    manager.invokeAction(id, QStringLiteral("open"));
    QCOMPARE(actionSpy.count(), 1);
    QCOMPARE(actionSpy.at(0).at(0).toUInt(), id);
    QCOMPARE(actionSpy.at(0).at(1).toString(), QStringLiteral("open"));
    QCOMPARE(closeSpy.count(), 1);
    QCOMPARE(closeSpy.at(0).at(1).toUInt(), 2U);
    QCOMPARE(manager.rowCount(), 0);
}

void NotificationManagerTest::expirationAndCloseReason()
{
    NotificationManager manager;
    QSignalSpy closeSpy(&manager, &NotificationManager::NotificationClosed);
    const uint expiringId = manager.Notify({}, 0, {}, QStringLiteral("Expiring"),
                                           {}, {}, {}, 1);
    QTRY_COMPARE_WITH_TIMEOUT(manager.rowCount(), 0, 1500);
    QCOMPARE(closeSpy.at(0).at(0).toUInt(), expiringId);
    QCOMPARE(closeSpy.at(0).at(1).toUInt(), 1U);

    const uint requestedId = manager.Notify({}, 0, {}, QStringLiteral("Close"),
                                            {}, {}, {}, 0);
    manager.CloseNotification(requestedId);
    QCOMPARE(closeSpy.count(), 2);
    QCOMPARE(closeSpy.at(1).at(1).toUInt(), 3U);
}

QTEST_MAIN(NotificationManagerTest)
#include "notificationmanager_test.moc"
