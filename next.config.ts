import type { NextConfig } from 'next';

const config: NextConfig = {
  serverExternalPackages: ['openhongguo', 'heic-convert'],
  outputFileTracingIncludes: {
    '/api/*': ['./node_modules/openhongguo/dist/**/*', './node_modules/libheif-js/**/*'],
  },
};

export default config;
