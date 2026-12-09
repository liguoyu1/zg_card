declare global {
  const GEM_SKU_MAP: typeof import('../../utils/xsolla').GEM_SKU_MAP
  const IAP_GEM_MAP: typeof import('../../utils/apple_iap').IAP_GEM_MAP
  const addGems: typeof import('../../utils/database').addGems
  const addGemsFromXsolla: typeof import('../../utils/database').addGemsFromXsolla
  const addGold: typeof import('../../utils/database').addGold
  const appendCorsHeaders: typeof import('../../../../../../node_modules/h3').appendCorsHeaders
  const appendCorsPreflightHeaders: typeof import('../../../../../../node_modules/h3').appendCorsPreflightHeaders
  const appendHeader: typeof import('../../../../../../node_modules/h3').appendHeader
  const appendHeaders: typeof import('../../../../../../node_modules/h3').appendHeaders
  const appendResponseHeader: typeof import('../../../../../../node_modules/h3').appendResponseHeader
  const appendResponseHeaders: typeof import('../../../../../../node_modules/h3').appendResponseHeaders
  const assertMethod: typeof import('../../../../../../node_modules/h3').assertMethod
  const cachedEventHandler: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/cache').cachedEventHandler
  const cachedFunction: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/cache').cachedFunction
  const calculateElo: typeof import('../../utils/database').calculateElo
  const calculateRank: typeof import('../../utils/database').calculateRank
  const callNodeListener: typeof import('../../../../../../node_modules/h3').callNodeListener
  const checkMatchStatus: typeof import('../../utils/database').checkMatchStatus
  const checkin: typeof import('../../utils/database').checkin
  const clearResponseHeaders: typeof import('../../../../../../node_modules/h3').clearResponseHeaders
  const clearSession: typeof import('../../../../../../node_modules/h3').clearSession
  const closeConnections: typeof import('../../utils/database').closeConnections
  const closeSupportTicket: typeof import('../../utils/database').closeSupportTicket
  const createAnnouncement: typeof import('../../utils/database').createAnnouncement
  const createApp: typeof import('../../../../../../node_modules/h3').createApp
  const createAppEventHandler: typeof import('../../../../../../node_modules/h3').createAppEventHandler
  const createError: typeof import('../../../../../../node_modules/h3').createError
  const createEvent: typeof import('../../../../../../node_modules/h3').createEvent
  const createEventStream: typeof import('../../../../../../node_modules/h3').createEventStream
  const createPaymentToken: typeof import('../../utils/xsolla').createPaymentToken
  const createRoom: typeof import('../../utils/database').createRoom
  const createRouter: typeof import('../../../../../../node_modules/h3').createRouter
  const createSupportTicket: typeof import('../../utils/database').createSupportTicket
  const createToken: typeof import('../../utils/database').createToken
  const defaultContentType: typeof import('../../../../../../node_modules/h3').defaultContentType
  const defineCachedEventHandler: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/cache').defineCachedEventHandler
  const defineCachedFunction: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/cache').defineCachedFunction
  const defineEventHandler: typeof import('../../../../../../node_modules/h3').defineEventHandler
  const defineLazyEventHandler: typeof import('../../../../../../node_modules/h3').defineLazyEventHandler
  const defineNitroErrorHandler: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/error/utils').defineNitroErrorHandler
  const defineNitroPlugin: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/plugin').defineNitroPlugin
  const defineNodeListener: typeof import('../../../../../../node_modules/h3').defineNodeListener
  const defineNodeMiddleware: typeof import('../../../../../../node_modules/h3').defineNodeMiddleware
  const defineRenderHandler: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/renderer').defineRenderHandler
  const defineRequestMiddleware: typeof import('../../../../../../node_modules/h3').defineRequestMiddleware
  const defineResponseMiddleware: typeof import('../../../../../../node_modules/h3').defineResponseMiddleware
  const defineRouteMeta: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/meta').defineRouteMeta
  const defineTask: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/task').defineTask
  const defineWebSocket: typeof import('../../../../../../node_modules/h3').defineWebSocket
  const defineWebSocketHandler: typeof import('../../../../../../node_modules/h3').defineWebSocketHandler
  const deleteAccount: typeof import('../../utils/database').deleteAccount
  const deleteCookie: typeof import('../../../../../../node_modules/h3').deleteCookie
  const deviceLogin: typeof import('../../utils/database').deviceLogin
  const dynamicEventHandler: typeof import('../../../../../../node_modules/h3').dynamicEventHandler
  const ensurePlayerSaveTable: typeof import('../../utils/database').ensurePlayerSaveTable
  const ensureSupportTicketTable: typeof import('../../utils/database').ensureSupportTicketTable
  const eventHandler: typeof import('../../../../../../node_modules/h3').eventHandler
  const exchangeCurrency: typeof import('../../utils/database').exchangeCurrency
  const fetchWithEvent: typeof import('../../../../../../node_modules/h3').fetchWithEvent
  const fromNodeMiddleware: typeof import('../../../../../../node_modules/h3').fromNodeMiddleware
  const fromPlainHandler: typeof import('../../../../../../node_modules/h3').fromPlainHandler
  const fromWebHandler: typeof import('../../../../../../node_modules/h3').fromWebHandler
  const getBalance: typeof import('../../utils/database').getBalance
  const getCookie: typeof import('../../../../../../node_modules/h3').getCookie
  const getHeader: typeof import('../../../../../../node_modules/h3').getHeader
  const getHeaders: typeof import('../../../../../../node_modules/h3').getHeaders
  const getLeaderboard: typeof import('../../utils/database').getLeaderboard
  const getMethod: typeof import('../../../../../../node_modules/h3').getMethod
  const getPlayerArchive: typeof import('../../utils/database').getPlayerArchive
  const getPlayerProfile: typeof import('../../utils/database').getPlayerProfile
  const getPlayerRank: typeof import('../../utils/database').getPlayerRank
  const getPlayerSaveVersion: typeof import('../../utils/database').getPlayerSaveVersion
  const getProxyRequestHeaders: typeof import('../../../../../../node_modules/h3').getProxyRequestHeaders
  const getQuery: typeof import('../../../../../../node_modules/h3').getQuery
  const getRankName: typeof import('../../utils/database').getRankName
  const getRequestFingerprint: typeof import('../../../../../../node_modules/h3').getRequestFingerprint
  const getRequestHeader: typeof import('../../../../../../node_modules/h3').getRequestHeader
  const getRequestHeaders: typeof import('../../../../../../node_modules/h3').getRequestHeaders
  const getRequestHost: typeof import('../../../../../../node_modules/h3').getRequestHost
  const getRequestIP: typeof import('../../../../../../node_modules/h3').getRequestIP
  const getRequestPath: typeof import('../../../../../../node_modules/h3').getRequestPath
  const getRequestProtocol: typeof import('../../../../../../node_modules/h3').getRequestProtocol
  const getRequestURL: typeof import('../../../../../../node_modules/h3').getRequestURL
  const getRequestWebStream: typeof import('../../../../../../node_modules/h3').getRequestWebStream
  const getResponseHeader: typeof import('../../../../../../node_modules/h3').getResponseHeader
  const getResponseHeaders: typeof import('../../../../../../node_modules/h3').getResponseHeaders
  const getResponseStatus: typeof import('../../../../../../node_modules/h3').getResponseStatus
  const getResponseStatusText: typeof import('../../../../../../node_modules/h3').getResponseStatusText
  const getRouteRules: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/route-rules').getRouteRules
  const getRouterParam: typeof import('../../../../../../node_modules/h3').getRouterParam
  const getRouterParams: typeof import('../../../../../../node_modules/h3').getRouterParams
  const getSession: typeof import('../../../../../../node_modules/h3').getSession
  const getTransactions: typeof import('../../utils/database').getTransactions
  const getValidatedQuery: typeof import('../../../../../../node_modules/h3').getValidatedQuery
  const getValidatedRouterParams: typeof import('../../../../../../node_modules/h3').getValidatedRouterParams
  const guestLogin: typeof import('../../utils/database').guestLogin
  const handleCacheHeaders: typeof import('../../../../../../node_modules/h3').handleCacheHeaders
  const handleCors: typeof import('../../../../../../node_modules/h3').handleCors
  const handleUserValidation: typeof import('../../utils/xsolla').handleUserValidation
  const initDatabase: typeof import('../../utils/database').initDatabase
  const isCorsOriginAllowed: typeof import('../../../../../../node_modules/h3').isCorsOriginAllowed
  const isError: typeof import('../../../../../../node_modules/h3').isError
  const isEvent: typeof import('../../../../../../node_modules/h3').isEvent
  const isEventHandler: typeof import('../../../../../../node_modules/h3').isEventHandler
  const isMethod: typeof import('../../../../../../node_modules/h3').isMethod
  const isPreflightRequest: typeof import('../../../../../../node_modules/h3').isPreflightRequest
  const isStream: typeof import('../../../../../../node_modules/h3').isStream
  const isWebResponse: typeof import('../../../../../../node_modules/h3').isWebResponse
  const joinMatchQueue: typeof import('../../utils/database').joinMatchQueue
  const lazyEventHandler: typeof import('../../../../../../node_modules/h3').lazyEventHandler
  const leaveMatchQueue: typeof import('../../utils/database').leaveMatchQueue
  const listAnnouncements: typeof import('../../utils/database').listAnnouncements
  const listSupportTickets: typeof import('../../utils/database').listSupportTickets
  const login: typeof import('../../utils/database').login
  const nitroPlugin: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/plugin').nitroPlugin
  const parseCookies: typeof import('../../../../../../node_modules/h3').parseCookies
  const platformLogin: typeof import('../../utils/database').platformLogin
  const pollGameActions: typeof import('../../utils/database').pollGameActions
  const prisma: typeof import('../../utils/database').prisma
  const promisifyNodeListener: typeof import('../../../../../../node_modules/h3').promisifyNodeListener
  const proxyRequest: typeof import('../../../../../../node_modules/h3').proxyRequest
  const purchasePlayerAsset: typeof import('../../utils/database').purchasePlayerAsset
  const readBody: typeof import('../../../../../../node_modules/h3').readBody
  const readFormData: typeof import('../../../../../../node_modules/h3').readFormData
  const readMultipartFormData: typeof import('../../../../../../node_modules/h3').readMultipartFormData
  const readRawBody: typeof import('../../../../../../node_modules/h3').readRawBody
  const readValidatedBody: typeof import('../../../../../../node_modules/h3').readValidatedBody
  const register: typeof import('../../utils/database').register
  const removeResponseHeader: typeof import('../../../../../../node_modules/h3').removeResponseHeader
  const resolveXsollaAmount: typeof import('../../utils/xsolla').resolveXsollaAmount
  const runTask: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/task').runTask
  const sanitizeStatusCode: typeof import('../../../../../../node_modules/h3').sanitizeStatusCode
  const sanitizeStatusMessage: typeof import('../../../../../../node_modules/h3').sanitizeStatusMessage
  const savePlayerArchive: typeof import('../../utils/database').savePlayerArchive
  const sealSession: typeof import('../../../../../../node_modules/h3').sealSession
  const send: typeof import('../../../../../../node_modules/h3').send
  const sendError: typeof import('../../../../../../node_modules/h3').sendError
  const sendIterable: typeof import('../../../../../../node_modules/h3').sendIterable
  const sendNoContent: typeof import('../../../../../../node_modules/h3').sendNoContent
  const sendProxy: typeof import('../../../../../../node_modules/h3').sendProxy
  const sendRedirect: typeof import('../../../../../../node_modules/h3').sendRedirect
  const sendStream: typeof import('../../../../../../node_modules/h3').sendStream
  const sendWebResponse: typeof import('../../../../../../node_modules/h3').sendWebResponse
  const serveStatic: typeof import('../../../../../../node_modules/h3').serveStatic
  const setCookie: typeof import('../../../../../../node_modules/h3').setCookie
  const setHeader: typeof import('../../../../../../node_modules/h3').setHeader
  const setHeaders: typeof import('../../../../../../node_modules/h3').setHeaders
  const setResponseHeader: typeof import('../../../../../../node_modules/h3').setResponseHeader
  const setResponseHeaders: typeof import('../../../../../../node_modules/h3').setResponseHeaders
  const setResponseStatus: typeof import('../../../../../../node_modules/h3').setResponseStatus
  const spendGems: typeof import('../../utils/database').spendGems
  const spendGold: typeof import('../../utils/database').spendGold
  const splitCookiesString: typeof import('../../../../../../node_modules/h3').splitCookiesString
  const submitGameAction: typeof import('../../utils/database').submitGameAction
  const syncBalance: typeof import('../../utils/database').syncBalance
  const toEventHandler: typeof import('../../../../../../node_modules/h3').toEventHandler
  const toNodeListener: typeof import('../../../../../../node_modules/h3').toNodeListener
  const toPlainHandler: typeof import('../../../../../../node_modules/h3').toPlainHandler
  const toWebHandler: typeof import('../../../../../../node_modules/h3').toWebHandler
  const toWebRequest: typeof import('../../../../../../node_modules/h3').toWebRequest
  const unsealSession: typeof import('../../../../../../node_modules/h3').unsealSession
  const updatePlayerStats: typeof import('../../utils/database').updatePlayerStats
  const updateSession: typeof import('../../../../../../node_modules/h3').updateSession
  const useAppConfig: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/config').useAppConfig
  const useBase: typeof import('../../../../../../node_modules/h3').useBase
  const useEvent: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/context').useEvent
  const useNitroApp: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/app').useNitroApp
  const useRuntimeConfig: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/config').useRuntimeConfig
  const useSession: typeof import('../../../../../../node_modules/h3').useSession
  const useStorage: typeof import('../../../../../../node_modules/nitropack/dist/runtime/internal/storage').useStorage
  const validateXsollaUserToken: typeof import('../../utils/xsolla').validateXsollaUserToken
  const verifyAppleReceipt: typeof import('../../utils/apple_iap').verifyAppleReceipt
  const verifyIAPReceipt: typeof import('../../utils/database').verifyIAPReceipt
  const verifyJws: typeof import('../../utils/apple_iap').verifyJws
  const verifyStoreKit2Jws: typeof import('../../utils/apple_iap').verifyStoreKit2Jws
  const verifyToken: typeof import('../../utils/database').verifyToken
  const verifyWebhookSignature: typeof import('../../utils/xsolla').verifyWebhookSignature
  const writeEarlyHints: typeof import('../../../../../../node_modules/h3').writeEarlyHints
}
// for type re-export
declare global {
  // @ts-ignore
  export type { TokenPayload } from '../../utils/database'
  import('../../utils/database')
}
export { useNitroApp } from 'nitropack/runtime/internal/app';
export { useRuntimeConfig, useAppConfig } from 'nitropack/runtime/internal/config';
export { defineNitroPlugin, nitroPlugin } from 'nitropack/runtime/internal/plugin';
export { defineCachedFunction, defineCachedEventHandler, cachedFunction, cachedEventHandler } from 'nitropack/runtime/internal/cache';
export { useStorage } from 'nitropack/runtime/internal/storage';
export { defineRenderHandler } from 'nitropack/runtime/internal/renderer';
export { defineRouteMeta } from 'nitropack/runtime/internal/meta';
export { getRouteRules } from 'nitropack/runtime/internal/route-rules';
export { useEvent } from 'nitropack/runtime/internal/context';
export { defineTask, runTask } from 'nitropack/runtime/internal/task';
export { defineNitroErrorHandler } from 'nitropack/runtime/internal/error/utils';
export { appendCorsHeaders, appendCorsPreflightHeaders, appendHeader, appendHeaders, appendResponseHeader, appendResponseHeaders, assertMethod, callNodeListener, clearResponseHeaders, clearSession, createApp, createAppEventHandler, createError, createEvent, createEventStream, createRouter, defaultContentType, defineEventHandler, defineLazyEventHandler, defineNodeListener, defineNodeMiddleware, defineRequestMiddleware, defineResponseMiddleware, defineWebSocket, defineWebSocketHandler, deleteCookie, dynamicEventHandler, eventHandler, fetchWithEvent, fromNodeMiddleware, fromPlainHandler, fromWebHandler, getCookie, getHeader, getHeaders, getMethod, getProxyRequestHeaders, getQuery, getRequestFingerprint, getRequestHeader, getRequestHeaders, getRequestHost, getRequestIP, getRequestPath, getRequestProtocol, getRequestURL, getRequestWebStream, getResponseHeader, getResponseHeaders, getResponseStatus, getResponseStatusText, getRouterParam, getRouterParams, getSession, getValidatedQuery, getValidatedRouterParams, handleCacheHeaders, handleCors, isCorsOriginAllowed, isError, isEvent, isEventHandler, isMethod, isPreflightRequest, isStream, isWebResponse, lazyEventHandler, parseCookies, promisifyNodeListener, proxyRequest, readBody, readFormData, readMultipartFormData, readRawBody, readValidatedBody, removeResponseHeader, sanitizeStatusCode, sanitizeStatusMessage, sealSession, send, sendError, sendIterable, sendNoContent, sendProxy, sendRedirect, sendStream, sendWebResponse, serveStatic, setCookie, setHeader, setHeaders, setResponseHeader, setResponseHeaders, setResponseStatus, splitCookiesString, toEventHandler, toNodeListener, toPlainHandler, toWebHandler, toWebRequest, unsealSession, updateSession, useBase, useSession, writeEarlyHints } from 'h3';
export { IAP_GEM_MAP, verifyJws, verifyStoreKit2Jws, verifyAppleReceipt } from '/Users/guoyuli/Documents/code_s/zg_card/server/utils/apple_iap';
export { prisma, ensurePlayerSaveTable, ensureSupportTicketTable, verifyToken, createToken, calculateElo, calculateRank, getRankName, guestLogin, deviceLogin, deleteAccount, register, login, platformLogin, getPlayerProfile, updatePlayerStats, getLeaderboard, getPlayerRank, joinMatchQueue, leaveMatchQueue, checkMatchStatus, createRoom, submitGameAction, pollGameActions, getBalance, addGemsFromXsolla, verifyIAPReceipt, addGems, exchangeCurrency, syncBalance, purchasePlayerAsset, savePlayerArchive, getPlayerSaveVersion, getPlayerArchive, spendGems, addGold, checkin, listAnnouncements, createAnnouncement, spendGold, getTransactions, createSupportTicket, listSupportTickets, closeSupportTicket, initDatabase, closeConnections } from '/Users/guoyuli/Documents/code_s/zg_card/server/utils/database';
export { validateXsollaUserToken, GEM_SKU_MAP, createPaymentToken, handleUserValidation, resolveXsollaAmount, verifyWebhookSignature } from '/Users/guoyuli/Documents/code_s/zg_card/server/utils/xsolla';