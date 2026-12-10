const express = require('express');
const router = express.Router();
const path = require('path');
const fs = require('fs');
const multer = require('multer');

const {
  getAuthorPublications,
  getAuthorManuscripts,
  getAuthorManuscriptById,
  downloadAuthorManuscriptVersion,
  downloadAuthorHighlightedVersion,
  submitManuscript,
  getReviewerComments,
  submitRevision,
} = require('../Controller/author.controller');

const { protect, authorize } = require('../middleware/auth.middleware');

// Multer setup for PDF/DOCX uploads
const uploadDir = path.join(process.cwd(), 'uploads', 'manuscripts');
if (!fs.existsSync(uploadDir)) {
  fs.mkdirSync(uploadDir, { recursive: true });
}

const storage = multer.diskStorage({
  destination: (req, file, cb) => cb(null, uploadDir),
  filename: (req, file, cb) => {
    const uniqueSuffix = `${Date.now()}-${Math.round(Math.random() * 1e9)}`;
    cb(null, `${uniqueSuffix}${path.extname(file.originalname).toLowerCase()}`);
  },
});

const upload = multer({
  storage,
  limits: { fileSize: 15 * 1024 * 1024 },
  fileFilter: (req, file, cb) => {
    const ext = path.extname(file.originalname).toLowerCase();
    if (!['.pdf', '.docx'].includes(ext)) {
      return cb(new Error('Only PDF and DOCX files are allowed.'));
    }
    cb(null, true);
  },
});

router.use('/author', protect, authorize('Author'));

router.get('/author/publications', getAuthorPublications);
router.get('/author/manuscripts', getAuthorManuscripts);
router.get('/author/manuscripts/:id', getAuthorManuscriptById);

router.get('/author/manuscripts/:id/versions/:versionNumber/file', downloadAuthorManuscriptVersion);
router.get('/author/manuscripts/:id/versions/:versionNumber/highlighted-file', downloadAuthorHighlightedVersion);

router.post('/author/manuscripts', upload.single('file'), submitManuscript);
router.get('/author/manuscripts/:id/reviewer-comments', getReviewerComments);
router.post(
  '/author/manuscripts/:id/revise',
  upload.fields([
    { name: 'file', maxCount: 1 },
    { name: 'highlightedFile', maxCount: 1 },
    { name: 'responseFile', maxCount: 1 },
  ]),
  submitRevision
);

router.use((err, req, res, next) => {
  if (err instanceof multer.MulterError || err?.message?.includes('Only PDF and DOCX')) {
    return res.status(400).json({ message: err.message });
  }
  next(err);
});

module.exports = router;