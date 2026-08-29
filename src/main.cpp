#include "applicationmanager.h"
#include "compositorconnection.h"
#include "systembroker.h"
#include "notificationmanager.h"

#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QDebug>
#include <QCommandLineParser>

int main(int argc, char *argv[])
{
    QCoreApplication::setAttribute(Qt::AA_ShareOpenGLContexts);
    QGuiApplication application(argc, argv);
    QCoreApplication::setApplicationName(QStringLiteral("Hyper Shell"));
    QCoreApplication::setOrganizationName(QStringLiteral("Hyper"));
    QGuiApplication::setDesktopFileName(QStringLiteral("hyper-shell"));

    QCommandLineParser parser;
    parser.addHelpOption();
    const QCommandLineOption clientOption(QStringLiteral("client"),
        QStringLiteral("Run as the wlroots system-shell client"));
    parser.addOption(clientOption);
    parser.process(application);

    ApplicationManager applicationManager;
    CompositorConnection compositorConnection;
    SystemBroker systemBroker;
    NotificationManager notificationManager;
    QObject::connect(&applicationManager, &ApplicationManager::activationRequested,
                     &compositorConnection, &CompositorConnection::activate);
    QObject::connect(&compositorConnection, &CompositorConnection::surfaceReady,
                     &applicationManager, &ApplicationManager::markSurfaceReady);
    QObject::connect(&compositorConnection, &CompositorConnection::launchRequested,
                     &applicationManager, [&applicationManager](const QString &applicationId) {
                         applicationManager.launch(applicationId);
                     });
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("applicationManager"), &applicationManager);
    engine.rootContext()->setContextProperty(QStringLiteral("compositorConnection"), &compositorConnection);
    engine.rootContext()->setContextProperty(QStringLiteral("systemBroker"), &systemBroker);
    engine.rootContext()->setContextProperty(QStringLiteral("notificationManager"), &notificationManager);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed,
                     &application, [] { qCritical() << "Hyper Shell QML failed to load"; },
                     Qt::QueuedConnection);
    engine.loadFromModule(QStringLiteral("Hyper.Shell"),
        parser.isSet(clientOption) ? QStringLiteral("ShellClient") : QStringLiteral("Main"));

    if (engine.rootObjects().isEmpty()) {
        return EXIT_FAILURE;
    }

    return application.exec();
}
