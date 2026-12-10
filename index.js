const express = require('express');
const cors = require('cors');
const path = require('path');
const morgan = require('morgan');
const multer = require('multer');
require('dotenv').config();

const { protect, authorize } = require('./middleware/auth.middleware');
const { getAuthorPublications } = require('./Controller/author.controller');

const app = express();
const PORT = process.env.PORT || 5000;

// Middlewares
app.use(cors());
app.use(morgan(process.env.NODE_ENV === 'production' ? 'combined' : 'dev'));
app.use(express.json());
app.use(express.urlencoded({ extended: true }));

// Static folder for uploaded PDFs/DOCX
app.use('/uploads', express.static(path.join(__dirname, 'uploads')));

// Core Role & Feature Routes
app.use('/api/auth', require('./routes/authroutes'));
app.use('/api/admin', require('./routes/adminRoutes'));
app.use('/api/administrator', require('./routes/administratorRoutes'));
app.use('/api', require('./routes/authorroutes'));
app.use('/api/manuscripts', require('./routes/manuscriptroutes'));
app.use('/api/editor', require('./routes/editorroutes'));
app.use('/api/reviewer', require('./routes/reviewerroutes'));
app.use('/api/notifications', require('./routes/notificationroutes'));

// Groupmate Author Publications Endpoint Alias (GET /api/publications)
app.get('/api/publications', protect, authorize('Author'), getAuthorPublications);

// Health Check
app.get('/', (req, res) => {
  res.json({
    success: true,
    message: 'Journal Manuscript Backend API is running!',
  });
});

// 404 Handler for unknown API routes
app.use('/api', (req, res) => {
  res.status(404).json({
    success: false,
    message: `API endpoint not found: ${req.method} ${req.originalUrl}`,
  });
});

// Global Error Handler (prevents HTML responses on Multer / JSON parse errors)
app.use((err, req, res, next) => {
  if (err instanceof multer.MulterError) {
    return res.status(400).json({
      success: false,
      message:
        err.code === 'LIMIT_FILE_SIZE'
          ? 'File size exceeds the 15 MB limit.'
          : `File upload error: ${err.message}`,
    });
  }

  if (err instanceof SyntaxError && err.status === 400 && 'body' in err) {
    return res.status(400).json({
      success: false,
      message: 'Invalid JSON payload.',
    });
  }

  if (err) {
    return res.status(err.status || 400).json({
      success: false,
      message: err.message || 'Invalid request.',
    });
  }

  next();
});

app.listen(PORT, '0.0.0.0', () => {
  console.log(`Server running on http://localhost:${PORT}`);
});