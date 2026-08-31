# --- deps stage ---
FROM node:20-alpine AS deps
WORKDIR /app
COPY package*.json ./
RUN npm ci --omit=dev

# --- final stage ---
FROM node:20-alpine AS runner
WORKDIR /app
RUN apk add --no-cache dumb-init curl
COPY --from=deps /app/node_modules ./node_modules
COPY . .
# make sure ownership matches the user we will run as
RUN chown -R node:node /app
USER node
ENV NODE_ENV=production
EXPOSE 3000
CMD ["dumb-init","node","server.js"]