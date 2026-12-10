const express = require('express');
const router = express.Router();

const {
  getMyNotifications,
  markNotificationAsRead,
  markAllNotificationsAsRead,
} = require('../Controller/notification.controller');

const { protect } = require('../middleware/auth.middleware');

router.use(protect);

router.get('/', getMyNotifications);
router.patch('/read-all', markAllNotificationsAsRead);
router.put('/read-all', markAllNotificationsAsRead);
router.patch('/:id/read', markNotificationAsRead);
router.put('/:id/read', markNotificationAsRead);

module.exports = router;