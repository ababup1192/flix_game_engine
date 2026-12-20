const {deflateSync, crc32} = require('node:zlib')

function word(n) {
  const data = Buffer.alloc(4)
  data.writeUInt32BE(n)
  return data
}

function chunk(name, data) {
  const payload = Buffer.concat([Buffer.from(name), data])
  return Buffer.concat([word(data.length), payload, word(crc32(payload))])
}

exports.rgb = function rgb(width, height, rows) {
  if (rows.length !== height * (width * 3 + 1)) throw Error('Invalid PNG row length')
  return Buffer.concat([
    Buffer.from('89504e470d0a1a0a', 'hex'),
    chunk('IHDR', Buffer.concat([word(width), word(height), Buffer.from([8, 2, 0, 0, 0])])),
    chunk('IDAT', deflateSync(rows)), chunk('IEND', Buffer.alloc(0))
  ])
}
