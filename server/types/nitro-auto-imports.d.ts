// Nitro 构建时把 h3 与自身工具函数自动注入为全局（readBody / getQuery /
// defineEventHandler …）。运行时没问题，但 `npx tsc --noEmit` 不走 Nitro 的
// 插件，会把每个自动导入都当成「未定义」—— 这里长期挂着 87 条噪声错误，
// 真问题反而被淹掉。此文件只声明类型，不产生运行时代码。
//
// 签名刻意宽松（any / Promise<any>）：目的是让类型检查聚焦我们自己的代码，
// 而不是在这里重新发明 h3 的类型。

declare global {
  // ── 请求体 ──
  function readBody<T = any>(event: any): Promise<T>;
  // 不传 encoding 时 Nitro 返回字符串（签名校验与 JSON.parse 都按字符串用），
  // 之前声明成 Buffer 才冒出一堆误报。
  function readRawBody(event: any, encoding?: 'utf8' | 'utf-8' | false): Promise<string | undefined>;
  function readRawBody(event: any): Promise<string | undefined>;

  // ── 请求头 / 查询串 ──
  function getRequestHeader(event: any, name: string): string | undefined;
  function getHeader(event: any, name: string): string | undefined;
  function getQuery<T = any>(event: any): T;

  // ── 响应 ──
  function setResponseStatus(event: any, code: number): void;
  function setResponseHeader(event: any, name: string, value: string): void;
  function setResponseHeaders(event: any, headers: Record<string, string>): void;

  // ── 事件 ──
  function defineEventHandler<T = any>(
    handler: (event: any) => T | Promise<T>,
  ): (event: any) => T | Promise<T>;

  // ── 错误 ──
  function createError(input: {
    statusCode?: number;
    statusMessage?: string;
    message?: string;
    data?: any;
  }): Error & { statusCode?: number; statusMessage?: string; data?: any };
}

export {};
