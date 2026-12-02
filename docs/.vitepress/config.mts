import { defineConfig } from 'vitepress'

export default defineConfig({
  title: 'StageKit',
  description: 'A macro-powered, high-performance UIKit componentization & infinite-feed container framework',
  base: '/StageKit/',
  cleanUrls: true,
  lastUpdated: true,

  themeConfig: {
    search: {
      provider: 'local'
    },
    socialLinks: [
      { icon: 'github', link: 'https://github.com/FeliksLv01/StageKit' }
    ],
    footer: {
      message: 'Released under the MIT License.',
      copyright: 'Copyright © 2026 StageKit Contributors'
    }
  },

  locales: {
    root: {
      label: 'English',
      lang: 'en-US',
      themeConfig: {
        nav: [
          { text: 'Guide', link: '/guide/getting-started' },
          { text: 'Layout', link: '/guide/layout' },
          { text: 'API', link: '/api/reference' }
        ],
        sidebar: [
          {
            text: 'Guide',
            items: [
              { text: 'Getting Started', link: '/guide/getting-started' },
              { text: 'Pluggable Layout', link: '/guide/layout' },
              { text: 'Dependency Injection', link: '/guide/dependency-injection' },
              { text: 'Infinite-Feed Architecture', link: '/guide/infinite-feed' }
            ]
          },
          {
            text: 'Reference',
            items: [
              { text: 'Core API', link: '/api/reference' }
            ]
          }
        ]
      }
    },
    zh: {
      label: '简体中文',
      lang: 'zh-CN',
      link: '/zh/',
      title: 'StageKit',
      description: '基于 Swift 宏的高性能 UIKit 组件化与无限流容器框架',
      themeConfig: {
        nav: [
          { text: '指南', link: '/zh/guide/getting-started' },
          { text: '布局', link: '/zh/guide/layout' },
          { text: 'API', link: '/zh/api/reference' }
        ],
        sidebar: [
          {
            text: '使用指南',
            items: [
              { text: '快速开始', link: '/zh/guide/getting-started' },
              { text: '可插拔布局', link: '/zh/guide/layout' },
              { text: '作用域依赖注入', link: '/zh/guide/dependency-injection' },
              { text: '无限流架构', link: '/zh/guide/infinite-feed' }
            ]
          },
          {
            text: '参考',
            items: [
              { text: '核心 API', link: '/zh/api/reference' }
            ]
          }
        ],
        outline: { label: '本页目录' },
        docFooter: { prev: '上一页', next: '下一页' },
        lastUpdated: { text: '最后更新' }
      }
    }
  }
})
