SELECT JSON_OBJECT('id', Id, 'name', GuestName, 'photo', GuestAvatarUrl,
                   'status', Status, 'description', Description)
FROM Episode ORDER BY Id;
