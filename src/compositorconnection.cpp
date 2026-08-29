#include "compositorconnection.h"

#include <QDir>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>

CompositorConnection::CompositorConnection(QObject *parent)
    : QObject(parent)
{
    m_reconnectTimer.setInterval(1000);
    connect(&m_reconnectTimer, &QTimer::timeout,
            this, &CompositorConnection::connectToCompositor);
    connect(&m_socket, &QLocalSocket::readyRead,
            this, &CompositorConnection::processMessages);
    connect(&m_socket, &QLocalSocket::connected, this, [this] {
        m_reconnectTimer.stop();
        emit connectedChanged();
    });
    connect(&m_socket, &QLocalSocket::disconnected, this, [this] {
        resetState();
        emit connectedChanged();
        m_reconnectTimer.start();
    });
    connect(&m_socket, &QLocalSocket::errorOccurred, this, [this](QLocalSocket::LocalSocketError) {
        if (m_socket.state() == QLocalSocket::UnconnectedState && !m_reconnectTimer.isActive()) {
            m_reconnectTimer.start();
        }
    });
    connectToCompositor();
}

CompositorConnection::~CompositorConnection()
{
    m_reconnectTimer.stop();
    m_socket.disconnect(this);
    m_socket.abort();
}

int CompositorConnection::surfaceCount() const
{
    int count = 0;
    for (const auto surfaces : m_surfaceCounts) {
        count += surfaces;
    }
    return count;
}

QString CompositorConnection::activeApplicationId() const
{
    return m_activeApplicationId;
}

QVariantList CompositorConnection::surfaces() const
{
    return m_surfaces;
}

bool CompositorConnection::connected() const
{
    return m_socket.state() == QLocalSocket::ConnectedState;
}

void CompositorConnection::connectToCompositor()
{
    if (m_socket.state() != QLocalSocket::UnconnectedState) {
        return;
    }
    auto path = qEnvironmentVariable("HYPER_COMPOSITOR_IPC");
    if (path.isEmpty()) {
        path = QDir(QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation))
                   .filePath(QStringLiteral("hyper-shell-ipc-v1.sock"));
    }
    m_socket.connectToServer(path, QIODevice::ReadWrite);
}

void CompositorConnection::processMessages()
{
    m_buffer.append(m_socket.readAll());
    while (true) {
        const auto newline = m_buffer.indexOf('\n');
        if (newline < 0) {
            break;
        }
        const auto message = m_buffer.left(newline);
        m_buffer.remove(0, newline + 1);
        processMessage(message);
    }
}

void CompositorConnection::processMessage(const QByteArray &message)
{
    QJsonParseError error;
    const auto document = QJsonDocument::fromJson(message, &error);
    if (error.error != QJsonParseError::NoError || !document.isObject()) {
        return;
    }
    const auto object = document.object();
    if (object.value(QStringLiteral("version")).toInt() != 1) {
        return;
    }
    const auto event = object.value(QStringLiteral("event")).toString();
    if (event == QStringLiteral("connected")) {
        // The compositor sends its initial snapshot immediately after this
        // marker and both commonly arrive in one socket read. Preserve the
        // unread portion of that buffer while resetting the previous model.
        resetState(false);
        return;
    }
    const auto applicationId = object.value(QStringLiteral("applicationId")).toString();
    if (applicationId.isEmpty()) {
        return;
    }
    if (event == QStringLiteral("launch-requested")) {
        emit launchRequested(applicationId);
    } else if (event == QStringLiteral("surface-added")) {
        const auto surfaceId = object.value(QStringLiteral("surfaceId")).toVariant().toULongLong();
        QVariantMap surface {
            {QStringLiteral("surfaceId"), surfaceId},
            {QStringLiteral("applicationId"), applicationId},
            {QStringLiteral("title"), object.value(QStringLiteral("title")).toString()},
            {QStringLiteral("pid"), object.value(QStringLiteral("pid")).toVariant().toLongLong()},
            {QStringLiteral("active"), false},
        };
        m_surfaces.append(surface);
        m_surfaceCounts[applicationId] += 1;
        emit surfaceCountChanged();
        emit surfacesChanged();
        emit surfaceReady(applicationId);
    } else if (event == QStringLiteral("surface-removed")) {
        const auto surfaceId = object.value(QStringLiteral("surfaceId")).toVariant().toULongLong();
        for (qsizetype index = m_surfaces.size() - 1; index >= 0; --index) {
            if (m_surfaces.at(index).toMap().value(QStringLiteral("surfaceId")).toULongLong() == surfaceId) {
                m_surfaces.removeAt(index);
                emit surfacesChanged();
                break;
            }
        }
        const auto remaining = qMax(0, m_surfaceCounts.value(applicationId) - 1);
        if (remaining == 0) {
            m_surfaceCounts.remove(applicationId);
        } else {
            m_surfaceCounts.insert(applicationId, remaining);
        }
        emit surfaceCountChanged();
        if (m_activeApplicationId == applicationId && remaining == 0) {
            m_activeApplicationId.clear();
            emit activeApplicationIdChanged();
        }
    } else if (event == QStringLiteral("surface-focused")) {
        const auto surfaceId = object.value(QStringLiteral("surfaceId")).toVariant().toULongLong();
        bool surfaceStateChanged = false;
        for (qsizetype index = 0; index < m_surfaces.size(); ++index) {
            auto surface = m_surfaces.at(index).toMap();
            const bool active = surface.value(QStringLiteral("surfaceId")).toULongLong() == surfaceId;
            if (surface.value(QStringLiteral("active")).toBool() != active) {
                surface.insert(QStringLiteral("active"), active);
                m_surfaces[index] = surface;
                surfaceStateChanged = true;
            }
        }
        if (surfaceStateChanged) {
            emit surfacesChanged();
        }
        if (m_activeApplicationId != applicationId) {
            m_activeApplicationId = applicationId;
            emit activeApplicationIdChanged();
        }
    } else if (event == QStringLiteral("surface-updated")) {
        const auto surfaceId = object.value(QStringLiteral("surfaceId")).toVariant().toULongLong();
        for (qsizetype index = 0; index < m_surfaces.size(); ++index) {
            auto surface = m_surfaces.at(index).toMap();
            if (surface.value(QStringLiteral("surfaceId")).toULongLong() != surfaceId) {
                continue;
            }
            surface.insert(QStringLiteral("title"), object.value(QStringLiteral("title")).toString());
            m_surfaces[index] = surface;
            emit surfacesChanged();
            break;
        }
    }
}

void CompositorConnection::activate(const QString &applicationId)
{
    sendCommand(QStringLiteral("activate"), applicationId);
}

void CompositorConnection::close(const QString &applicationId)
{
    sendCommand(QStringLiteral("close"), applicationId);
}

void CompositorConnection::closeActive()
{
    close(m_activeApplicationId);
}

void CompositorConnection::sendCommand(const QString &command, const QString &applicationId)
{
    if (!connected() || applicationId.isEmpty()) {
        return;
    }
    QJsonObject object {
        {QStringLiteral("version"), 1},
        {QStringLiteral("command"), command},
        {QStringLiteral("applicationId"), applicationId},
    };
    m_socket.write(QJsonDocument(object).toJson(QJsonDocument::Compact));
    m_socket.write("\n");
    m_socket.flush();
}

void CompositorConnection::resetState(bool clearBuffer)
{
    const bool hadSurfaces = !m_surfaceCounts.isEmpty();
    const bool hadActiveApplication = !m_activeApplicationId.isEmpty();
    m_surfaceCounts.clear();
    m_surfaces.clear();
    m_activeApplicationId.clear();
    if (clearBuffer) {
        m_buffer.clear();
    }
    if (hadSurfaces) {
        emit surfaceCountChanged();
        emit surfacesChanged();
    }
    if (hadActiveApplication) {
        emit activeApplicationIdChanged();
    }
}
