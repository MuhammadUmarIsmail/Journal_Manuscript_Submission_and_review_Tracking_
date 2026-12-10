const express = require('express');
const router = express.Router();

const {
  getDashboard,
  getAllUsers,
  getPendingUsers,
  approveUser,
  rejectUser,
  getUserById,
  toggleUserSuspension,
  getAdministrators,
  getPublications,
  createPublication,
  assignAdministratorToPublication,
} = require('../Controller/admin.controller');

const { protect, authorize } = require('../middleware/auth.middleware');

// All routes require Admin authentication
router.use(protect, authorize('Admin'));

router.get('/dashboard', getDashboard);
router.get('/users', getAllUsers);
router.get('/users/pending', getPendingUsers);
router.patch('/users/:id/approve', approveUser);
router.post('/users/:id/approve', approveUser);
router.put('/users/:id/status', approveUser);
router.patch('/users/:id/reject', rejectUser);
router.get('/users/:id', getUserById);
router.patch('/users/:id/toggle-suspension', toggleUserSuspension);

router.get('/administrators', getAdministrators);
router.get('/publications', getPublications);
router.post('/publications', createPublication);
router.patch('/publications/:id/assign-administrator', assignAdministratorToPublication);

module.exports = router;