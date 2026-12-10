const express = require('express');
const router = express.Router();

const {
  register,
  login,
  getMe,
  changePassword,
} = require('../Controller/auth.controller');

const { protect } = require('../middleware/auth.middleware');

router.post('/register', register);
router.post('/login', login);
router.get('/me', protect, getMe);
router.patch('/change-password', protect, changePassword);
router.put('/change-password', protect, changePassword);

module.exports = router;