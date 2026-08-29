#pragma once

#include <QHash>
#include <QLocalSocket>
#include <QObject>
#include <QTimer>
#include <QVariantList>

class CompositorConnection final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int surfaceCount READ surfaceCount NOTIFY surfaceCountChanged)
    Q_PROPERTY(QString activeApplicationId READ activeApplicationId NOTIFY activeApplicationIdChanged)
    Q_PROPERTY(QVariantList surfaces READ surfaces NOTIFY surfacesChanged)
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged)

public:
    explicit CompositorConnection(QObject *parent = nullptr);
    ~CompositorConnection() override;

    int surfaceCount() const;
    QString activeApplicationId() const;
    QVariantList surfaces() const;
    bool connected() const;

    Q_INVOKABLE void activate(const QString &applicationId);
    Q_INVOKABLE void close(const QString &applicationId);
    Q_INVOKABLE void closeActive();

signals:
    void surfaceCountChanged();
    void activeApplicationIdChanged();
    void surfacesChanged();
    void connectedChanged();
    void surfaceReady(const QString &applicationId);
    void launchRequested(const QString &applicationId);

private:
    void connectToCompositor();
    void processMessages();
    void processMessage(const QByteArray &message);
    void sendCommand(const QString &command, const QString &applicationId);
    void resetState(bool clearBuffer = true);

    QLocalSocket m_socket;
    QTimer m_reconnectTimer;
    QByteArray m_buffer;
    QHash<QString, int> m_surfaceCounts;
    QVariantList m_surfaces;
    QString m_activeApplicationId;
};
