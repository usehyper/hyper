#include "compositorconnection.h"

#include <QLocalServer>
#include <QLocalSocket>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>
#include <memory>

class CompositorConnectionTest final : public QObject
{
    Q_OBJECT

private slots:
    void tracksSurfaceIdentityAndLifecycle();
};

void CompositorConnectionTest::tracksSurfaceIdentityAndLifecycle()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    const auto socketPath = directory.filePath(QStringLiteral("compositor.sock"));
    qputenv("HYPER_COMPOSITOR_IPC", socketPath.toUtf8());

    QLocalServer server;
    QVERIFY(server.listen(socketPath));
    CompositorConnection connection;
    QSignalSpy surfaceChanges(&connection, &CompositorConnection::surfacesChanged);
    QSignalSpy activeChanges(&connection, &CompositorConnection::activeApplicationIdChanged);

    QTRY_VERIFY_WITH_TIMEOUT(server.hasPendingConnections(), 2000);
    std::unique_ptr<QLocalSocket> peer(server.nextPendingConnection());
    QVERIFY(peer);

    peer->write("{\"version\":1,\"event\":\"connected\"}\n");
    peer->write("{\"version\":1,\"event\":\"surface-added\",\"surfaceId\":17,\"applicationId\":\"browser\",\"title\":\"Start\",\"pid\":411}\n");
    peer->flush();
    QTRY_COMPARE(connection.surfaceCount(), 1);
    QTRY_COMPARE(connection.surfaces().size(), 1);
    QCOMPARE(connection.surfaces().first().toMap().value(QStringLiteral("surfaceId")).toULongLong(), 17ULL);
    QCOMPARE(connection.surfaces().first().toMap().value(QStringLiteral("title")).toString(), QStringLiteral("Start"));
    QVERIFY(!connection.surfaces().first().toMap().value(QStringLiteral("active")).toBool());

    peer->write("{\"version\":1,\"event\":\"surface-focused\",\"surfaceId\":17,\"applicationId\":\"browser\",\"title\":\"Start\",\"pid\":411}\n");
    peer->flush();
    QTRY_COMPARE(connection.activeApplicationId(), QStringLiteral("browser"));
    QTRY_VERIFY(connection.surfaces().first().toMap().value(QStringLiteral("active")).toBool());

    peer->write("{\"version\":1,\"event\":\"surface-updated\",\"surfaceId\":17,\"applicationId\":\"browser\",\"title\":\"Hyper docs\",\"pid\":411}\n");
    peer->flush();
    QTRY_COMPARE(connection.surfaces().first().toMap().value(QStringLiteral("title")).toString(), QStringLiteral("Hyper docs"));

    peer->write("{\"version\":1,\"event\":\"surface-removed\",\"surfaceId\":17,\"applicationId\":\"browser\",\"title\":\"Hyper docs\",\"pid\":411}\n");
    peer->flush();
    QTRY_COMPARE(connection.surfaceCount(), 0);
    QTRY_VERIFY(connection.surfaces().isEmpty());
    QVERIFY(surfaceChanges.count() >= 4);
    QVERIFY(activeChanges.count() >= 1);

    qunsetenv("HYPER_COMPOSITOR_IPC");
}

QTEST_GUILESS_MAIN(CompositorConnectionTest)
#include "compositorconnection_test.moc"
