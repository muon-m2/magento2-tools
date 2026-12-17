<?php

declare(strict_types=1);

namespace {Vendor}\{Module}\Model\Resolver;

use Magento\Framework\Exception\NoSuchEntityException;
use Magento\Framework\GraphQl\Config\Element\Field;
use Magento\Framework\GraphQl\Exception\GraphQlInputException;
use Magento\Framework\GraphQl\Exception\GraphQlNoSuchEntityException;
use Magento\Framework\GraphQl\Query\ResolverInterface;
use Magento\Framework\GraphQl\Schema\Type\ResolveInfo;
use {Vendor}\{Module}\Api\{Entity}RepositoryInterface;

/**
 * GraphQL resolver: fetch a single {Entity} by id.
 */
class Get{Entity} implements ResolverInterface
{
    /**
     * @param \{Vendor}\{Module}\Api\{Entity}RepositoryInterface $repository
     */
    public function __construct(
        private readonly {Entity}RepositoryInterface $repository,
    ) {
    }

    /**
     * Resolve a single {Entity} by id.
     *
     * @param \Magento\Framework\GraphQl\Config\Element\Field $field
     * @param mixed $context
     * @param \Magento\Framework\GraphQl\Schema\Type\ResolveInfo $info
     * @param mixed[]|null $value
     * @param mixed[]|null $args
     * @return mixed[]
     * @throws \Magento\Framework\GraphQl\Exception\GraphQlInputException
     * @throws \Magento\Framework\GraphQl\Exception\GraphQlNoSuchEntityException
     */
    public function resolve(Field $field, $context, ResolveInfo $info, ?array $value = null, ?array $args = null): array
    {
        if (empty($args['id'])) {
            throw new GraphQlInputException(__('Argument "id" is required.'));
        }

        try {
            $entity = $this->repository->getById((int) $args['id']);
        } catch (NoSuchEntityException $e) {
            throw new GraphQlNoSuchEntityException(__('No {entity} with ID %1.', [$args['id']]), $e);
        }

        return [
            'id' => $entity->getEntityId(),
            'name' => $entity->getName(),
            'created_at' => $entity->getCreatedAt(),
            'updated_at' => $entity->getUpdatedAt(),
        ];
    }
}
