const { sql, poolPromise } = require('../db');

const parseId = (value) => {
  const id = Number(value);
  return Number.isInteger(id) && id > 0 ? id : null;
};

// 1. GET /api/notifications
const getMyNotifications = async (req, res) => {
  try {
    const userId = req.user.UserID;
    const pool = await poolPromise;

    const [listRes, countRes] = await Promise.all([
      pool.request()
        .input('UserID', sql.Int, userId)
        .query(`
          SELECT TOP 50
            NotificationID,
            UserID,
            Title,
            Message,
            RelatedManuscriptID,
            TargetType,
            TargetID,
            CAST(IsRead AS BIT) AS IsRead,
            CreatedAt
          FROM Notifications
          WHERE UserID = @UserID
          ORDER BY CreatedAt DESC, NotificationID DESC
        `),
      pool.request()
        .input('UserID', sql.Int, userId)
        .query(`
          SELECT COUNT(*) AS unreadCount
          FROM Notifications
          WHERE UserID = @UserID
            AND (IsRead = 0 OR IsRead IS NULL)
        `),
    ]);

    const notifications = listRes.recordset;
    const unreadCount = countRes.recordset[0]?.unreadCount || 0;

    return res.status(200).json({
      success: true,
      count: notifications.length,
      total: notifications.length,
      unreadCount,
      notifications,
    });
  } catch (error) {
    console.error('Get notifications error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to retrieve notifications.',
      error: error.message,
    });
  }
};

// 2. PATCH /api/notifications/:id/read
const markNotificationAsRead = async (req, res) => {
  try {
    const notificationId = parseId(req.params.id);
    const userId = req.user.UserID;

    if (!notificationId) {
      return res.status(400).json({
        success: false,
        message: 'Invalid notification ID.',
      });
    }

    const pool = await poolPromise;
    const updateRes = await pool.request()
      .input('NotificationID', sql.Int, notificationId)
      .input('UserID', sql.Int, userId)
      .query(`
        UPDATE Notifications
        SET IsRead = 1
        OUTPUT
          INSERTED.NotificationID,
          INSERTED.UserID,
          INSERTED.Title,
          INSERTED.Message,
          INSERTED.RelatedManuscriptID,
          INSERTED.TargetType,
          INSERTED.TargetID,
          CAST(INSERTED.IsRead AS BIT) AS IsRead,
          INSERTED.CreatedAt
        WHERE NotificationID = @NotificationID
          AND UserID = @UserID
      `);

    const updatedNotification = updateRes.recordset[0];
    if (!updatedNotification) {
      return res.status(404).json({
        success: false,
        message: 'Notification not found.',
      });
    }

    return res.status(200).json({
      success: true,
      message: 'Notification marked as read.',
      notification: updatedNotification,
    });
  } catch (error) {
    console.error('Mark notification as read error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to update notification.',
      error: error.message,
    });
  }
};

// 3. PATCH /api/notifications/read-all
const markAllNotificationsAsRead = async (req, res) => {
  try {
    const userId = req.user.UserID;
    const pool = await poolPromise;

    const result = await pool.request()
      .input('UserID', sql.Int, userId)
      .query(`
        UPDATE Notifications
        SET IsRead = 1
        WHERE UserID = @UserID
          AND (IsRead = 0 OR IsRead IS NULL)
      `);

    const updatedCount = result.rowsAffected[0] || 0;

    return res.status(200).json({
      success: true,
      message: 'All notifications marked as read.',
      updatedCount,
    });
  } catch (error) {
    console.error('Mark all notifications as read error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to update notifications.',
      error: error.message,
    });
  }
};

module.exports = {
  getMyNotifications,
  markNotificationAsRead,
  markAllNotificationsAsRead,
};